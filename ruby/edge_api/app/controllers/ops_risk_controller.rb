# frozen_string_literal: true

# /ops/risk: what staff decide about fraud, for the web server only. Reading is
# /ops/graphql; core checks the session and the role behind every change here
# and writes it to the audit log.
#
#   POST   reviews/:id/decision  {approve, note, remember: [kinds]}
#   POST   entries               {kind, value, trust, note}
#   DELETE entries/:id
#   POST   rules/try             {name, operation, do: ALLOW|HOLD|BLOCK, conditions: [{signal, op, value}]}
#   POST   rules                 the same, to switch it on
#   DELETE rules/:id
class OpsRiskController < ApplicationController
  include WebServerOnly

  V1 = Jwallet::Core::V1

  STATUSES = { "session_ended" => :unauthorized, "not_allowed" => :forbidden, "no_such_review" => :not_found }.freeze

  before_action { refuse(:forbidden, "shared_demo", SharedDemo::MESSAGE) if SharedDemo.on? && action_name != "try_rule" }

  rescue_from(GRPC::Unavailable, GRPC::DeadlineExceeded) do
    refuse(:service_unavailable, "RETRY", "We could not do that just now. Try again.")
  end
  rescue_from(GRPC::InvalidArgument) { |e| refuse(:unprocessable_content, "INVALID", e.details) }
  rescue_from(GRPC::FailedPrecondition) do |e|
    code = e.metadata["error-code"].to_s
    refuse(STATUSES.fetch(code, :conflict), code, e.details)
  end

  def decide
    decided = call(:decide_risk_review, V1::DecideRiskReviewRequest, review_id: text(:id), approve: yes?(:approve),
                                                                     note: text(:note), remember: words(:remember))
    # Core has refunded; the card's part still has to be sent. One that cannot
    # be started now is found by the recovery sweep.
    decided.refunds.each { start(it) if RefundWorkflows.needs_workflow?(it) }
    render json: { status: decided.status, refunded: decided.refunds.sum { it.amount.amount_minor } }
  end

  def add_entry
    added = call(:add_risk_entry, V1::AddRiskEntryRequest, kind: text(:kind), value: text(:value), trust: yes?(:trust),
                                                           note: text(:note))
    render json: { id: added.id }, status: :created
  end

  def remove_entry
    call(:remove_risk_entry, V1::RemoveRiskEntryRequest, id: text(:id))
    head :no_content
  end

  def try_rule
    request = V1::TryRiskRuleRequest.new(operator_token: session_token, rule:)
    trial = CoreClient.risk.try_risk_rule(request, deadline: CoreClient.deadline)
    render json: { checked: trial.checked, matched: trial.matched, matched_amount: trial.matched_amount.amount_minor,
                   currency: trial.matched_amount.currency, fraud: trial.fraud, unchanged: trial.unchanged }
  end

  def add_rule
    render json: { id: call(:add_risk_rule, V1::AddRiskRuleRequest, rule:).id }, status: :created
  end

  def remove_rule
    call(:remove_risk_rule, V1::RemoveRiskRuleRequest, id: text(:id))
    head :no_content
  end

  private

  def call(rpc, message, **)
    CoreClient.risk.public_send(rpc, message.new(operator_token: session_token, ip: client_ip, **), deadline: CoreClient.deadline)
  end

  def start(refund)
    RefundWorkflows.start(refund)
  rescue StandardError => e
    Rails.logger.error("refund #{refund.id} waits for the recovery sweep: #{e.class}")
  end

  def rule
    conditions = Array(params[:conditions]).first(20).map do |given|
      value = Float(given[:value].to_s, exception: false) || (yes_no(given[:value]) ? 1 : 0)
      V1::RiskCondition.new(signal: OperatorSessions.text(given[:signal]), op: OperatorSessions.text(given[:op]), value:)
    end
    V1::RiskRule.new(name: text(:name), operation: text(:operation), action: text(:do), conditions:)
  end

  def session_token = OperatorSessions.text(request.headers["X-Ops-Session"])
  def text(name) = OperatorSessions.text(params[name])
  def words(name) = Array(params[name]).first(10).map { OperatorSessions.text(it) }
  def yes?(name) = yes_no(params[name])
  def yes_no(value) = ActiveModel::Type::Boolean.new.cast(value) || false
end
