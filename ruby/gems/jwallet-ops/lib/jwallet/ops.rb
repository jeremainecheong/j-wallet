# frozen_string_literal: true

require "graphql"
require "json"
require "jwallet/policy"
require "sequel"
require "jwallet/shared/db_login"

# Read-only ops console: customer timelines, fraud reviews, reconciliation exceptions,
# disputes, ledger lookups and the audit log. It reads through a SELECT-only database role and offers no
# mutations; any action goes through the service that owns the data.
module Jwallet
  module Ops
  end
end

require_relative "ops/read_db"
require_relative "ops/uuid"
require_relative "ops/queries/recon_exceptions"
require_relative "ops/queries/disputes"
require_relative "ops/queries/ledger_lookup"
require_relative "ops/queries/audit_log"
require_relative "ops/queries/timeline"
require_relative "ops/queries/risk"
require_relative "ops/queries/status_checks"
require_relative "ops/types"
require_relative "ops/types/risk"
require_relative "ops/schema"
require_relative "ops/graphql_app"
