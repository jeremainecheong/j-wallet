# frozen_string_literal: true

# Times in parameters: whole unix seconds.
module UnixTimes
  LAST = 253_402_300_799 # the end of the year 9999, the most a protobuf timestamp holds

  private

  def time_param(name, required: true)
    return if params[name].blank? && !required

    seconds = Integer(params[name].to_s, 10, exception: false)
    return Google::Protobuf::Timestamp.new(seconds:) if seconds&.between?(0, LAST)

    raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} must be a unix time", param: name.to_s)
  end
end
