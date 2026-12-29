# frozen_string_literal: true

require "json_schemer"
require "yaml"

# openapi/v1.yaml held against what the API really answers. Every /v1 response
# in the request specs passes through check!, so a field that is added,
# renamed or dropped without its description fails the spec that shows it.
module OpenapiContract
  PATH = Rails.root.join("openapi/v1.yaml")
  DOCUMENT = YAML.safe_load_file(PATH)
  VERBS = %w[get post put patch delete].freeze

  module_function

  # The document with every described object closed: a property the
  # description does not name is an error here, though clients must ignore it.
  def strict
    @strict ||= JSONSchemer.openapi(close(DOCUMENT))
  end

  def close(node)
    case node
    when Hash
      closed = node.transform_values { close(it) }
      node["type"] == "object" && node.key?("properties") ? closed.merge("additionalProperties" => false) : closed
    when Array then node.map { close(it) }
    else node
    end
  end

  # [path template, path item] for a request path, literal segments first.
  def path_item(path)
    DOCUMENT["paths"].select { |template, _| match?(template, path) }.min_by { |template, _| template.count("{") }
  end

  def match?(template, path) = path.match?(/\A#{Regexp.escape(template).gsub(/\\\{\w+\\\}/, '[^/]+')}\z/)

  # Problems with one response, as readable strings.
  def problems(verb, path, status, body)
    template, item = path_item(path)
    operation = item&.fetch(verb, nil)
    return ["#{verb.upcase} #{path} is not in openapi/v1.yaml"] unless operation
    return ["#{operation['operationId']} does not document status #{status}"] unless operation["responses"].key?(status.to_s)

    pointer = ["paths", template, verb, "responses", status.to_s]
    schema = strict.ref("##{(response_pointer(pointer) + %w[content application/json schema]).map { "/#{escape(it)}" }.join}")
    schema.validate(JSON.parse(body)).map { |error| "#{operation['operationId']} #{status}: #{error['error']}" }
  end

  # Follows the $ref to components/responses that most responses are.
  def response_pointer(pointer)
    ref = DOCUMENT.dig(*pointer)["$ref"]
    ref ? ref.delete_prefix("#/").split("/") : pointer
  end

  def escape(segment) = segment.gsub("~", "~0").gsub("/", "~1").gsub("{", "%7B").gsub("}", "%7D")
end

RSpec.configure do |config|
  config.after(type: :request) do |example|
    next if example.exception || response.nil? || !request.path.start_with?("/v1/") || example.metadata[:off_contract]
    next if response.status == 403 # only the dashboard's sessions have roles; an API key may do everything

    expect(OpenapiContract.problems(request.request_method.downcase, request.path, response.status, response.body)).to eq([])
  end
end
