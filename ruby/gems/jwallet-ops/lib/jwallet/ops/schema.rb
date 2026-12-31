# frozen_string_literal: true

module Jwallet
  module Ops
    # Query objects for one request. The database is fetched on first use, so
    # a query that reads no data (such as introspection) never connects.
    class QuerySet
      def initialize(&db)
        @db = db
      end

      def recon = @recon ||= Queries::ReconExceptions.new(@db.call)
      def disputes = @disputes ||= Queries::Disputes.new(@db.call)
      def risk = @risk ||= Queries::Risk.new(@db.call)
      def audit = @audit ||= Queries::AuditLog.new(@db.call)
      def timeline = @timeline ||= Queries::Timeline.new(@db.call)
      def status = @status ||= Queries::StatusChecks.new(@db.call)
      def ledger = @ledger ||= Queries::LedgerLookup.new(@db.call)
    end

    class QueryType < GraphQL::Schema::Object
      graphql_name "Query"

      field :operator, Types::Operator, null: false, description: "Who is signed in"
      field :audit_events, [Types::AuditEvent], null: false, description: "Security events, newest first; ADMIN only" do
        argument :action, String, required: false
        argument :actor_id, String, required: false
        argument :page_views, Boolean, required: false, default_value: true, description: "Include pages operators opened"
        argument :limit, Int, required: false, default_value: 100
      end
      field :recon_exceptions, [Types::ReconException], null: false do
        argument :status, Types::ReconStatus, required: false, default_value: "open"
        argument :kind, String, required: false
        argument :owner, String, required: false
        argument :currency, String, required: false
        argument :limit, Int, required: false, default_value: 100
      end
      field :recon_summary, Types::ReconSummary, null: false, description: "Open exceptions only"
      field :recon_runs, [Types::ReconRun], null: false do
        argument :limit, Int, required: false, default_value: 20
      end
      field :disputes, [Types::Dispute], null: false do
        argument :statuses, [String], required: false
        argument :open_only, Boolean, required: false, default_value: false
        argument :merchant_id, ID, required: false
        argument :limit, Int, required: false, default_value: 100
      end
      field :dispute, Types::Dispute do
        argument :id, ID
      end
      field :ledger_lookup, Types::LedgerLookup, null: false do
        description "Journals for a journal id, a reference id, or type:reference_id"
        argument :query, String
      end

      field :status_checks, [Types::StatusCheck], null: false,
                                                  description: "What the last check behind the public status page found"

      field :customer_timeline, Types::Timeline, null: false, description: "What happened to one buyer or shop, newest first" do
        argument :kind, Types::CustomerKind
        argument :id, ID
        argument :group, Types::TimelineGroup, required: false
        argument :cursor, String, required: false
        argument :limit, Int, required: false, default_value: 40
      end
      field :risk_summary, Types::RiskSummary, null: false
      field :risk_reviews, [Types::RiskReview], null: false do
        argument :view, Types::RiskView, required: false, default_value: "OPEN"
        argument :limit, Int, required: false, default_value: 100
      end
      field :risk_review, Types::RiskReview do
        argument :id, ID
      end
      field :risk_findings, [Types::RiskFinding], null: false
      field :risk_entries, [Types::RiskEntry], null: false
      field :risk_rules, [Types::RiskRule], null: false

      def operator = context[:operator]

      def audit_events(**)
        unless Jwallet::Policy.staff(context[:operator].role).may?("audit.read")
          raise GraphQL::ExecutionError.new("Only administrators can read the audit log", extensions: { "code" => "FORBIDDEN" })
        end

        queries.audit.list(**)
      end

      def recon_exceptions(**) = queries.recon.list(**)
      def recon_summary = queries.recon.summary
      def recon_runs(limit:) = queries.recon.runs(limit:)

      def disputes(open_only:, statuses: nil, **)
        statuses = Queries::Disputes::OPEN_STATUSES if open_only && statuses.nil?
        queries.disputes.list(statuses:, **)
      end

      def dispute(id:) = queries.disputes.find(id)

      def customer_timeline(**)
        queries.timeline.call(**)
      rescue ArgumentError => e
        raise GraphQL::ExecutionError, e.message
      end

      def status_checks = queries.status.list

      def ledger_lookup(query:) = queries.ledger.call(query)

      def risk_summary = queries.risk.summary
      def risk_reviews(**) = queries.risk.reviews(**)
      def risk_review(id:) = queries.risk.review(id)
      def risk_findings = queries.risk.findings
      def risk_entries = queries.risk.entries
      def risk_rules = queries.risk.rules

      private

      def queries = context[:queries]
    end

    class Schema < GraphQL::Schema
      query QueryType
      complexity_cost_calculation_mode(:future)
      max_depth 8
      max_complexity 500
      default_max_page_size 500
    end
  end
end
