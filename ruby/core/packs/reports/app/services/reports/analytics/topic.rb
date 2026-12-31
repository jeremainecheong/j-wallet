# frozen_string_literal: true

require "json"

module Reports
  module Analytics
    # The Kafka topic with the id of every journal, as they are committed, and
    # the changefeed that fills it.
    #
    # Now and then the changefeed says "resolved": every journal committed up to
    # that moment has been sent. That is what makes an exact report possible.
    #
    # Partitions are assigned, not shared out by a consumer group, because how
    # far we have read is kept next to the ledger (Epoch) and not in Kafka.
    class Topic
      NAME = "jwallet.journals.v1"
      SINK = "external://journals_topic"
      ALIVE = %w[running pending paused pause-requested reverting].freeze
      # The messages we would go on from are gone.
      LOST = %i[auto_offset_reset offset_out_of_range].freeze
      NOT_YET = %i[unknown_topic_or_part unknown_partition unknown_topic].freeze
      CREATE = "CREATE CHANGEFEED INTO '#{SINK}' WITH format = 'json', resolved = '1s', min_checkpoint_frequency = '1s', " \
               "%s AS SELECT id FROM ledger.journals".freeze

      # Must start over: what was sent meanwhile cannot be read any more.
      class Gap < StandardError; end

      # Makes sure the changefeed runs. A lost one goes on from cursor, as long
      # as the database still remembers. Yields when it started one.
      def self.keep_filled(db, cursor)
        if db.fetch("SELECT status FROM [SHOW CHANGEFEED JOBS] WHERE sink_uri = '#{SINK}'").select_map(:status).intersect?(ALIVE)
          return
        end

        db.run(format(CREATE, cursor ? "cursor = '#{cursor}'" : "initial_scan = 'no'"))
        yield if block_given?
      rescue Sequel::DatabaseError => e
        raise if cursor.nil? || Jwallet::Shared::Db.lost?(e)

        raise Gap, "the changefeed cannot go on from #{cursor}: #{e.message.lines.first}"
      end

      def initialize(brokers)
        require "rdkafka"
        @config = { "bootstrap.servers": brokers, "client.id": "jwallet-reports-feed" }
      end

      # {partition => the offset the next message will get}, or nil while there is no topic.
      def ends
        counting = consumer
        found = partitions&.to_h { |part| [part, counting.query_watermark_offsets(NAME, part).last] }
        found unless found && found.empty?
      ensure
        counting&.close
      end

      def partitions
        admin = Rdkafka::Config.new(@config).admin
        admin.metadata(NAME).topics.first&.fetch(:partitions)&.map { it[:partition_id] }
      rescue Rdkafka::RdkafkaError => e
        raise unless NOT_YET.include?(e.code)
      ensure
        admin&.close
      end

      # Reads on from {partition => offset}.
      def open(positions)
        raise Gap, "the topic has other partitions than before" unless partitions&.sort == positions.keys.sort

        list = Rdkafka::Consumer::TopicPartitionList.new
        list.add_topic_and_partitions_with_offsets(NAME, positions)
        @reading = consumer.tap { it.assign(list) }
      end

      def close
        @reading&.close
        @reading = nil
      end

      # What came: [ids of journals, {partition => [next_offset, resolved or nil]}]
      def read(timeout_ms:, most:)
        ids = []
        reached = {}
        @reading.poll_batch(timeout_ms, max_items: most).each do |message|
          value = JSON.parse(message.payload)
          resolved = value.dig("__crdb__", "resolved")
          ids << value.fetch("id") unless resolved
          reached[message.partition] = [message.offset + 1, resolved || reached.dig(message.partition, 1)]
        end
        [ids.uniq, reached]
      rescue Rdkafka::RdkafkaError => e
        raise unless LOST.include?(e.code)

        raise Gap, "messages are gone from the topic: #{e.message}"
      end

      private

      def consumer
        Rdkafka::Config.new(@config.merge("group.id": "reports-feed", "enable.auto.commit": false, "auto.offset.reset": "error",
                                          "enable.partition.eof": false, "fetch.wait.max.ms": 100)).consumer
      end
    end
  end
end
