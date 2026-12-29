# frozen_string_literal: true

# For staff: whether old data is being removed, and who a deleted account
# belonged to.
class OpsPersonalDataController < ApplicationController
  include OpsWriting

  WORDS = { role: "Only an administrator can look this up.",
            missing: "Nothing is kept for that account. Check the number, or it is more than 5 years old." }.freeze

  def show
    found = call(:get_data_cleanup, V1::GetDataCleanupRequest.new(staff:))
    rules = found.rules.map do |rule|
      { key: rule.key, what: rule.what, keep: rule.keep, ran_at: time(rule.ran_at_unix), removed: rule.removed,
        removed_total: rule.removed_total }
    end
    render json: { rules:, scheduled: found.scheduled, held: found.held, deleted: found.deleted, may_look_up: found.may_look_up }
  end

  def look_up
    request = V1::LookUpDeletedAccountRequest.new(staff:, buyer_id: text(:account).strip, reason: text(:reason, limit: 400))
    response.headers["Cache-Control"] = "no-store"
    render json: call(:look_up_deleted_account, request).to_h
  end

  private

  def call(name, request) = CoreClient.personal_data.public_send(name, request, deadline: CoreClient.deadline)
end
