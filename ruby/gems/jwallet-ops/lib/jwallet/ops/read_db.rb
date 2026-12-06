# frozen_string_literal: true

module Jwallet
  module Ops
    # The console's database connection. Every session is read-only and has a
    # statement timeout, on top of the ops_reader role having SELECT only, so a
    # slow ops query cannot hold up the services that move money.
    module ReadDb
      module_function

      def connect(url = ENV.fetch("OPS_DATABASE_URL"), max_connections: Integer(ENV.fetch("OPS_DB_POOL", "5")),
                  statement_timeout: ENV.fetch("OPS_STATEMENT_TIMEOUT", "5s"))
        db = Sequel.connect(url, max_connections:, after_connect: lambda { |conn|
          conn.exec("SET default_transaction_read_only = on")
          conn.exec("SET statement_timeout = #{conn.escape_literal(statement_timeout)}")
        })
        db.extension(:pg_json)
        db
      end
    end
  end
end
