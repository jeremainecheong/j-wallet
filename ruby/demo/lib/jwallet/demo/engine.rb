# frozen_string_literal: true

module Jwallet
  module Demo
    # Owns the world's life: build it when there is none (or when the Stripe
    # fake restarted and forgot its half, or a release brought other people),
    # keep it moving, start it over.
    class Engine
      # Statuses a visitor may see: building, ready, failed.
      Status = Data.define(:state, :percent, :step)

      attr_reader :status, :bursts, :follow, :trips

      def initialize(db:, admin:, stripe:, temporal: nil, days: Integer(ENV.fetch("DEMO_DAYS", "180")),
                     scale: Float(ENV.fetch("DEMO_SCALE", "0.6")), utc_offset: Engine.utc_offset,
                     log: ->(message) { warn message })
        @db = WebhookDispatcher.prepare(db)
        @admin = admin
        @stripe = stripe
        @temporal = temporal
        @options = { days:, scale:, utc_offset: }
        @log = log
        @status = Status.new(state: "building", percent: 0, step: "Opening the shops")
        @lock = Mutex.new
        Risk.mode = "observe" # people the demo plays are never stopped; visitors go through core, which decides itself
      end

      # "+0800" or "-0330", as `date +%z` prints it.
      def self.utc_offset(text = ENV.fetch("DEMO_UTC_OFFSET", "+0000"))
        match = text.match(/\A([+-])(\d{2}):?(\d{2})\z/) or raise ArgumentError, "DEMO_UTC_OFFSET looks like +0800"
        sign, hours, minutes = match.captures
        ((hours.to_i * 3600) + (minutes.to_i * 60)) * (sign == "-" ? -1 : 1)
      end

      # Where it went wrong, in our own code: the libraries' lines would fill the log before it.
      def self.trace(error)
        lines = error.backtrace.to_a
        (lines.first(2) + lines.drop(2).grep_v(%r{/gems/(?!jwallet)}).first(10)).join("\n")
      end

      # The next time it is DEMO_RESET_HOUR o'clock where the audience lives.
      def self.next_night(now, utc_offset, hour: Integer(ENV.fetch("DEMO_RESET_HOUR", "4")))
        local = now.getutc + utc_offset
        due = Time.utc(local.year, local.month, local.day, hour) - utc_offset
        due > now ? due : due + (24 * 60 * 60)
      end

      def start
        keep_fresh if Demo.shared?
        Guard.check_stripe!(@stripe)
        World.prepare!(@admin)
        Billing.plans(@db) # publishes the price list on an empty database
        Guard.check_database!(@admin)
        world = World.load(@admin)
        return go_live(world) if world&.ready? && world.same_cast? && world.stripe_seed == stripe_seed

        rebuild
      end

      # Returns false when a build is already under way.
      def reset
        return false unless @lock.synchronize { @status.state != "building" && show("building", 0, "Clearing yesterday away") }

        Thread.new { rebuild }
        true
      end

      def rebuild
        @live&.stop
        @bursts&.stop
        @bursts = @follow = @trips = nil
        show("building", 1, "Clearing the shelves")
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        world = quietly { build }
        go_live(world)
        @log.call("demo: ready in #{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round} s")
      rescue StandardError => e
        @log.call("demo: build failed: #{e.class}: #{e.message}\n#{Engine.trace(e)}")
        show("failed", 0, "Something went wrong while setting up")
      end

      def watch(role:, since:) = @live ? @live.watch(role:, since:) : { "cursor" => 0, "events" => [] }

      # What a shop sells from links, for the example website: slug to the link's public code.
      def for_sale(shop)
        return {} unless @status.state == "ready"

        Catalog::LINKS.select { |link| link.shop == shop }.to_h { |link| [link.slug, @world.link(link)["code"]] }
      end

      def door = Door.new(db: @db, admin: @admin, world: @world)

      private

      def build
        World.new.save(@admin, status: "BUILDING") # mark the database as ours before touching it
        Wipe.new(@admin).call
        stripe_post.hold
        Timeline.drain
        Timeline.drain_events
        since = @admin.get(Sequel.lit("clock_timestamp()"))
        world = World.new
        world.stripe_seed = stripe_seed
        script = Script.new(ends_at: since, **@options)
        play(world, script)
        show("building", 88, "Putting everything in order")
        backdate = Backdate.new(@admin, log: @log)
        backdate.call(Timeline.drain, since:)
        Bills.plan_reminders(@db)
        show("building", 91, "Catching a thief")
        catch_thieves(world, script, backdate)
        show("building", 92, "Delivering the post")
        deliver(world, ends_at: Time.at(script.ends_at))
        remember(script)
        seal
        show("building", 94, "Checking the books")
        check_books(script)
        world.save(@admin, status: "READY")
        world
      end

      def deliver(world, ends_at:)
        regulars = ComingBack.new(db: @db, admin: @admin, world:, ends_at:)
        regulars.call
        PostRoom.new(@admin).call(Timeline.drain_events, ends_at:) { |since| regulars.post(since:) }
      end

      # The log of sealed journals begins with the finished world: whatever was sealed while its dates still
      # moved goes. The sealing process does the rest.
      def seal
        return unless LedgerLog.keeps_log?

        @admin.run("TRUNCATE ledger_log.logs CASCADE")
        LedgerLog.start_over(@db, reason: "The demo world was built again.")
      end

      # What the status page and support's inbox remember.
      def remember(script)
        StatusHistory.new(@db, ends_at: script.ends_at).write
        HelpQuestions.new(@db, @admin, ends_at: script.ends_at).write
      end

      def play(world, script)
        actions = Actions.new(db: @db, admin: @admin, stripe: @stripe, world:)
        progress = lambda do |day, days|
          stripe_post.hold if (day % 5).zero?
          show("building", 2 + (85 * day / days), day < days / 8 ? "Opening the shops" : "Living through month #{(day / 30) + 1}")
        end
        builder = Builder.new(actions:, script:, log: @log, progress:)
        Risk.with_mode("off") { builder.play } # Watch looks back afterwards, at the right dates
        @log.call("demo: #{builder.mishaps} mishaps") if builder.mishaps.positive?
      end

      # The events of both parts stay together for PostRoom.
      def catch_thieves(world, script, backdate)
        Watch.new(@admin, log: @log).look_back
        since = @admin.get(Sequel.lit("clock_timestamp()"))
        actions = Actions.new(db: @db, admin: @admin, stripe: @stripe, world:)
        desk = Door.new(db: @db, admin: @admin, world:)
        Trouble.new(actions, script.ends_at, desk: -> { desk.operator.fetch("session_token") }, log: @log).play
        backdate.call(Timeline.drain, since:)
      end

      def check_books(script)
        Reporting.new(db: @db, admin: @admin).call(utc_offset: @options[:utc_offset])
        found = Books.new(admin: @admin, stripe: @stripe, ends_at: script.ends_at, log: @log).check(days: script.days) or return
        @log.call("demo: reconciliation found #{found}")
        raise "the demo ledger does not balance" if found["ledger_integrity"].positive?
      end

      # While history is written nothing else may react to it: Stripe's
      # webhooks go nowhere and the schedules rest.
      def quietly
        webhook_url = @webhook_url ||= ENV.fetch("DEMO_STRIPE_WEBHOOK_URL") { @stripe.control("state").dig("webhooks", "url") }
        @temporal&.pause
        @stripe.control("reset", {})
        @stripe.control("clock/rest", { resting: true })
        @stripe.control("webhooks/config", { url: nil })
        yield.tap do
          opened = openings_of_open_disputes
          stripe_post.file(except: opened)
          @stripe.control("webhooks/config", { url: webhook_url })
          opened.each { |event_id| @stripe.control("webhooks/replay", { event_id: }) }
        end
      ensure
        @stripe.control("webhooks/config", { url: webhook_url }) if webhook_url
        @stripe.control("clock/rest", { resting: false })
        @temporal&.resume
      end

      # Open disputes need their workflow; Stripe's opening event starts it.
      def openings_of_open_disputes
        open = @db[Disputes::DISPUTES].where(status: Disputes::OPEN_STATUSES).select_map(:stripe_dispute_id)
        @stripe.all("events", { type: "charge.dispute.created" })
               .select { |event| open.include?(event.dig("data", "object", "id")) }.map { it["id"] }
      end

      def stripe_post = StripePost.new(@admin, @stripe)

      def go_live(world)
        @world = world
        actions = Actions.new(db: @db, admin: @admin, stripe: @stripe, world:)
        @live = Live.new(actions:, backdate: Backdate.new(@admin, log: @log), log: @log)
        @live.run
        @follow = Follow.new(actions:)
        @trips = Trips.new(actions:)
        bystander = world.buyer(Catalog::INES).fetch("wallet_id")
        @bursts = Bursts.new(db: Bursts.connect, onlooker: @db, bystander:, log: @log)
        @bursts.open
        show("ready", 100, "Ready")
      end

      # A shared demo starts over each night, and tries again after a failure:
      # nobody there can press the button.
      def keep_fresh
        @keep_fresh ||= Thread.new do
          due = Engine.next_night(Time.now, @options[:utc_offset])
          loop do
            sleep 60
            next unless Time.now >= due || @status.state == "failed"

            due = Engine.next_night(Time.now, @options[:utc_offset])
            reset
          end
        end
      end

      def stripe_seed = @stripe.control("state").fetch("seed")

      def show(state, percent, step) = @status = Status.new(state:, percent:, step:)
    end
  end
end
