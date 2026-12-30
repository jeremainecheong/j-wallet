# frozen_string_literal: true

module Placement
  # Copies everything a shop has, as it was at one moment in the past. Reading
  # the past takes no locks, so the shop's payments never wait for it. Later
  # changes are the Follower's work, from that same moment on.
  #
  # Several writers share the pages. Each page is one transaction, and writing
  # one again changes nothing, so an import that was cut off starts over.
  class Import
    PAGE = 1_000
    WRITERS = 4

    def initialize(source, copy, at:, writers: WRITERS)
      @source = source
      @copy = copy
      @at = at
      @writers = writers
      @rows = 0
      @lock = Mutex.new
    end

    # Returns how many rows it read.
    def call
      whole("onboarding.merchants", "onboarding.connected_accounts", "onboarding.restrictions", "rewards.programs",
            "ledger.ledger_accounts")
      in_parallel { |pages| each_account_page { |accounts| pages << -> { journals(accounts) } } }
      whole("ledger.balances", "ledger.balance_shards")
      paged("rewards.members")
      in_parallel { |pages| each_order_page { |ids| pages << -> { orders(ids) } } }
      paged("rewards.visits")
      paged("funds.releases")
      paged("funds.release_items")
      paged("integration.idempotency_requests")
      @rows
    end

    private

    def whole(*names) = names.each { |name| save(name => read(name, Audit.condition(name, @copy.merchant_id))) }

    # Page after page in the order of the primary key, over an index on the shop.
    def paged(name)
      in_parallel do |pages|
        table = Catalog[name]
        keys = table.key.join(", ")
        all = past("SELECT #{keys} FROM #{table} ::: WHERE #{Audit.condition(name, @copy.merchant_id)}")
        all.map(&:values).each_slice(PAGE) { |ids| pages << -> { save(name => by_key(table, keys, ids)) } }
      end
    end

    def by_key(table, keys, ids)
      read(table.name, "(#{keys}) IN (#{ids.map { |id| "(#{id.map { @source.literal(it) }.join(', ')})" }.join(', ')})")
    end

    def each_account_page
      @copy.accounts.each do |account|
        last = nil
        loop do
          after = last ? "AND (created_at, id) > (#{@source.literal(last[:created_at])}, '#{last[:id]}')" : ""
          page = past("SELECT id, journal_id, created_at FROM ledger.postings@postings_of_account ::: " \
                      "WHERE ledger_account_id = '#{account}' #{after} ORDER BY created_at, id LIMIT #{PAGE}")
          break if page.empty?

          yield page.map { it[:journal_id] }.uniq
          last = page.last
        end
      end
    end

    def journals(ids)
      save("ledger.journals" => read("ledger.journals", "id IN (#{quoted(ids)})"),
           "ledger.postings" => read("ledger.postings", "journal_id IN (#{quoted(ids)})"))
    end

    def each_order_page
      last = nil
      loop do
        after = last ? "AND (created_at, id) > (#{@source.literal(last[:created_at])}, '#{last[:id]}')" : ""
        page = past("SELECT id, created_at FROM orders.orders@orders_by_merchant ::: " \
                    "WHERE merchant_id = '#{@copy.merchant_id}' #{after} ORDER BY created_at, id LIMIT #{PAGE}")
        break if page.empty?

        yield page.map { it[:id] }
        last = page.last
      end
    end

    def orders(ids)
      save("orders.orders" => read("orders.orders", "id IN (#{quoted(ids)})"),
           **%w[orders.order_lines payments.payments payments.refunds]
             .to_h { |name| [name, read(name, "order_id IN (#{quoted(ids)})")] })
    end

    def read(name, condition)
      table = Catalog[name]
      columns = Catalog.columns(@source, table).map { %("#{it}") }.join(", ")
      past("SELECT row_to_json(r)::STRING AS row FROM (SELECT #{columns} FROM #{table} WHERE #{condition}) AS r :::")
        .map { JSON.parse(it[:row]) }
    end

    # ::: marks where the moment goes.
    def past(sql) = @source.fetch(sql.sub(":::", "AS OF SYSTEM TIME '#{@at}'")).all

    def save(changes)
      @copy.transaction do
        @copy.still_importing!(@at)
        changes.each { |name, rows| @copy.write(Catalog[name], rows) if rows.any? }
      end
      @lock.synchronize { @rows += changes.values.sum(&:size) }
    end

    def quoted(ids) = ids.map { "'#{it}'" }.join(", ")

    # Yields a queue of work that the writers share, and waits for them.
    def in_parallel
      pages = SizedQueue.new(@writers * 2)
      writers = Array.new(@writers) { Thread.new { work_through(pages) } }
      writers.each { it.report_on_exception = false }
      yield pages
      pages.close
      writers.each(&:join)
    rescue ClosedQueueError
      writers.each(&:join)
    end

    # A writer that fails ends the work of all.
    def work_through(pages)
      while (page = pages.pop) do page.call end
    rescue StandardError => e
      pages.close
      raise e
    end
  end
end
