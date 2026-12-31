# frozen_string_literal: true

require "json"
require "net/http"
require "sequel"
require "uri"

module Jwallet
  module Shared
    # The database user and password of this process, from Vault, where VAULT_ADDR
    # is set (Kubernetes). They are made for this process alone and last an hour.
    # Halfway through, a thread here fetches the next ones; connections made with
    # the old ones are closed when they are next taken from the pool, between
    # transactions, so nobody notices. The database drops the old user in the end.
    #
    # The process proves who it is with the token Kubernetes gives its pod.
    # While Vault is away, the process keeps the login it has and goes on asking.
    #
    # python/packages/jwallet_common/src/jwallet_common/db_login.py does the same.
    class DbLogin
      Login = Data.define(:user, :password, :token, :replace_at, :expires_at) do
        def inspect = "#<Login #{user}>"
        alias_method :to_s, :inspect
      end

      class Error < StandardError; end

      POD_TOKEN = "/var/run/secrets/vault/token"
      # Replaced after this share of its life. The spread keeps processes that started together apart.
      REPLACE_AFTER = (0.45..0.55)
      # Seconds between tries while Vault does not answer.
      FIRST_WAIT = 1
      LONGEST_WAIT = 5
      ROLE = "SELECT role_name FROM [SHOW GRANTS ON ROLE FOR CURRENT_USER]"
      # What the database says once the user is gone.
      GONE = Regexp.union(
        /password authentication failed/, /does not have login privilege/i, /(?:role|user) \S+ was concurrently dropped/,
        %r{(?:role|user|role/user) "?[\w-]+"? does not exist}
      )

      # Hears replaced(login) and failed(error); jwallet-telemetry sets one.
      module NoListener
        module_function

        def replaced(_login) = nil
        def failed(_error) = nil
      end

      @lock = Mutex.new

      class << self
        def listener = @listener || NoListener

        # A service may have connected before it began to measure.
        def listener=(listener)
          @listener = listener
          @lock.synchronize { @of_process }&.announce if listener
        end

        # The login of this process, or nil where there is no Vault.
        def of_process
          return if ENV["VAULT_ADDR"].to_s.empty?

          @lock.synchronize { @of_process ||= new(ENV.fetch("VAULT_ADDR")).tap { |login| at_exit { login.give_back } } }
        end

        # Sequel options that make every new connection use the login of the moment. The block gets each new connection.
        def options(login = of_process, &ready)
          return { after_connect: ready }.compact unless login

          { connect_opts_proc: ->(opts) { login.current.then { opts.update(user: it.user, password: it.password) } },
            after_connect: lambda { |conn|
              login.take_role(conn)
              ready&.call(conn)
            } }
        end

        # Makes the pool of a database replace connections of an earlier login.
        def watch(database, login = of_process)
          return database unless login

          database.extend(Refused).db_login = login
          database.pool.extend(Handover).db_login = login
          database
        end

        # Whoever keeps one connection for long, such as a stream, asks this now and then and starts anew when it says no.
        def current?(database, conn)
          !database.respond_to?(:db_login) || database.db_login.current?(conn.user)
        end
      end

      # token_file: read anew each time, because Kubernetes replaces the token too.
      def initialize(address, token_file: ENV.fetch("VAULT_TOKEN_FILE", POD_TOKEN), sleeper: ->(s) { sleep(s) })
        @address = URI(address)
        @token_file = token_file
        @sleeper = sleeper
        @fetching = Mutex.new
        @failed_at = Time.at(0)
        @roles = {}
        @given_back = false
      end

      # The newest login. Only the first call waits for Vault.
      def current
        login = @login || @fetching.synchronize { @login ||= fetch }
        keep_fresh
        login
      end

      # Tells the listener of the login there is, if there is one.
      def announce = @login&.then { DbLogin.listener.replaced(it) }

      # Works as the database role from then on (ruby_core), not as the user, because the user is new:
      # - a query of the past (AS OF SYSTEM TIME) fails for a user who did not exist then
      # - whatever the connection makes, such as a changefeed, would belong to a user who is gone in an hour
      def take_role(conn)
        role = @roles[conn.user] ||= conn.exec(ROLE).first&.fetch("role_name")
        conn.exec("SET ROLE #{conn.escape_identifier(role)}") if role
      end

      # Is a connection made as this user still made with the newest login?
      def current?(user) = @login.nil? || @login.user == user

      # The database refused this user, which happens when Vault was away for longer than the login lasted.
      def refused(user)
        @fetching.synchronize { replace if current?(user) && Time.now - @failed_at > FIRST_WAIT }
      rescue StandardError
        nil # Vault is still away, so the caller is refused again and says so
      end

      # At the end of the process: the database drops the user now rather than within the hour.
      def give_back
        @given_back = true
        @replacing&.kill
        [@login, @earlier].compact.each { call(Net::HTTP::Post, "auth/token/revoke-self", token: it.token) }
      rescue StandardError
        nil # they run out by themselves
      end

      private

      def keep_fresh
        return if @replacing&.alive? || @given_back

        @fetching.synchronize { @replacing = Thread.new { replace_forever } unless @replacing&.alive? || @given_back }
      end

      def replace_forever
        wait = FIRST_WAIT
        loop do
          login = @login
          @sleeper.call([login.replace_at - Time.now, 0].max)
          @fetching.synchronize { replace if login == @login }
          wait = FIRST_WAIT
        rescue StandardError
          # More often as the end comes near.
          longest = ((@login.expires_at - Time.now) / 4).clamp(FIRST_WAIT, LONGEST_WAIT)
          @sleeper.call([wait, longest].min * rand(0.5..1.0))
          wait *= 2
        end
      end

      # The old login is left to run out: transactions and streams may still be using it.
      def replace
        login = fetch
        @earlier = @login
        @login = login
      rescue StandardError => e
        @failed_at = Time.now
        DbLogin.listener.failed(e)
        raise
      end

      def fetch
        asked_at = Time.now
        jwt = File.read(@token_file).strip
        service = service_of(jwt)
        token = call(Net::HTTP::Post, "auth/kubernetes/login", body: { role: service, jwt: }).dig("auth", "client_token")
        made = call(Net::HTTP::Get, "database/creds/#{service}", token:)
        lasts = made.fetch("lease_duration")
        Login.new(user: made.dig("data", "username"), password: made.dig("data", "password"), token:,
                  replace_at: asked_at + (lasts * rand(REPLACE_AFTER)), expires_at: asked_at + lasts)
             .tap { DbLogin.listener.replaced(it) }
      end

      # Each service has a role in Vault named after its service account, which the token names.
      # Vault checks the token; this only reads it.
      def service_of(jwt)
        JSON.parse(jwt.split(".").fetch(1).tr("-_", "+/").unpack1("m")).dig("kubernetes.io", "serviceaccount", "name")
      end

      def call(verb, path, body: nil, token: nil)
        request = verb.new("/v1/#{path}")
        request["X-Vault-Token"] = token if token
        request.body = JSON.generate(body) if body
        # The database may take a moment to make a user when it is busy.
        answer = Net::HTTP.start(@address.host, @address.port, nil, open_timeout: 3, read_timeout: 15) { it.request(request) }
        raise Error, "Vault answered #{answer.code} to #{path}" unless answer.is_a?(Net::HTTPSuccess)

        answer.body.to_s.empty? ? {} : JSON.parse(answer.body)
      end

      # Extends a Sequel::Database: a user that was dropped is a lost connection, not a mistake in the query.
      module Refused
        attr_accessor :db_login

        private

        def disconnect_error?(error, opts) = super || GONE.match?(error.message)
      end

      # Extends a connection pool, as Sequel's own connection_validator does.
      module Handover
        attr_accessor :db_login

        private

        def acquire(*)
          retried = false
          begin
            loop do
              conn = super
              return conn if conn.nil? || db_login.current?(conn.user)

              sync { @allocated.delete(Sequel.current) }
              disconnect_acquired_connection(conn, *)
            end
          rescue Sequel::DatabaseConnectionError => e
            raise if retried || !GONE.match?(e.message)

            retried = true
            db_login.refused(refused_user(e))
            retry
          end
        end

        # "password authentication failed for user core-1798749277-x", "core-1798749277-x does not have login privilege"
        def refused_user(error) = error.message[/(?<=for user )[\w-]+|[\w-]+(?= does not have login)/]
      end
    end
  end
end
