# frozen_string_literal: true

require "json"
require "net/http"
require_relative "../events"

module Jwallet
  module Shared
    module Events
      # Puts the schemas into a schema registry, where every reader can look
      # them up, and has it refuse a change that would break one. It speaks the
      # API that Confluent's registry made common, so Apicurio can be swapped
      # for any other. Needs no gems: it runs before anything is installed.
      class Registry
        class Refused < StandardError; end
        class Unreachable < StandardError; end

        TYPE = "application/vnd.schemaregistry.v1+json"
        # What is written by the new shape can be read by everyone who knows any older one.
        RULE = "FORWARD_TRANSITIVE"
        DOWN = [SystemCallError, SocketError, EOFError, Net::OpenTimeout, Net::ReadTimeout].freeze

        def initialize(url, wait: 60)
          @url = URI(url)
          @wait = wait
        end

        def self.subject(topic, event_type, version) = "#{topic}-#{event_type}.v#{version}"

        # Registers every message, or none when one is refused. Returns the
        # subjects that are new or changed. messages: as from Events.messages.
        def publish(messages)
          connected do
            call(:Put, "/config", { compatibility: RULE })
            changed = messages.reject { |key, schema| known?(key, schema) }
            broken = problems(changed)
            raise Refused, broken.join("\n") if broken.any?

            changed.map { |key, schema| register(key, schema) }
          end
        end

        # What would break for a reader of the shapes in the registry.
        def problems(messages)
          connected do
            messages.flat_map do |key, schema|
              subject = Registry.subject(*key)
              status, answer = request(:Post, "/compatibility/subjects/#{subject}/versions?verbose=true", body(schema))
              next [] if status == 404 # the first of its kind
              raise Refused, "#{subject}: #{answer}" unless status == 200

              answer.fetch("is_compatible") ? [] : Array(answer["messages"]).map { "#{subject}: #{it}" }
            end
          end
        end

        private

        def known?(key, schema)
          status, = request(:Post, "/subjects/#{Registry.subject(*key)}", body(schema))
          status == 200
        end

        def register(key, schema)
          Registry.subject(*key).tap { |subject| call(:Post, "/subjects/#{subject}/versions", body(schema)) }
        end

        def body(schema) = { schemaType: "JSON", schema: JSON.generate(schema) }

        def call(method, path, body)
          status, answer = request(method, path, body)
          raise Refused, "#{path}: #{status} #{answer}" unless status == 200

          answer
        end

        def request(method, path, body)
          request = Net::HTTP.const_get(method).new("#{@url.path}#{path}", "Content-Type" => TYPE, "Accept" => TYPE)
          request.body = JSON.generate(body)
          response = @http.request(request)
          [response.code.to_i, JSON.parse(response.body)]
        rescue JSON::ParserError
          raise Refused, "#{@url} answered #{response.code} without JSON; is this a schema registry?"
        end

        # One connection for all requests; the first may have to wait for the registry to start.
        def connected
          return yield if @http

          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @wait
          begin
            Net::HTTP.start(@url.host, @url.port, use_ssl: @url.scheme == "https", open_timeout: 5, read_timeout: 30) do |http|
              raise EOFError, "still starting" unless http.get("#{@url.path}/subjects").code == "200"

              @http = http
              yield
            end
          rescue *DOWN => e
            late = Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            raise Unreachable, "no schema registry at #{@url} (#{e.message})" if late

            sleep 1
            retry
          ensure
            @http = nil
          end
        end
      end
    end
  end
end
