# frozen_string_literal: true

RSpec.describe OpenapiContract do
  let(:document) { described_class::DOCUMENT }
  let(:operations) do
    document["paths"].flat_map do |path, item|
      item.slice(*described_class::VERBS).map do |verb, op|
        ["#{verb} #{path}", op]
      end
    end.to_h
  end

  it "is a valid OpenAPI 3.1 document" do
    expect(JSONSchemer.openapi(document).validate.map { it["error"] }).to eq([])
  end

  it "describes every /v1 route, and no route that does not exist" do
    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:order_id|:id\b/, "{id}").gsub(/:(\w+)/, '{\1}')
      "#{route.verb.downcase} #{path}" if path.start_with?("/v1/") && !path.include?("*")
    end
    expect(operations.keys).to match_array(routes.uniq)
  end

  it "names one client library call per operation" do
    calls = operations.values.map { |op| op["x-sdk"].values_at("resource", "method") }
    expect(calls).to all(all(be_a(String)))
    expect(calls.uniq).to eq(calls)
  end

  it "gives every resource an example that fits its own schema" do
    schemas = document.dig("components", "schemas").select { |_, schema| schema["example"] }
    problems = schemas.flat_map do |name, schema|
      described_class.strict.schema(name).validate(schema["example"]).map { "#{name}: #{it['error']}" }
    end
    expect(problems).to eq([])
  end

  # Everything core sends to the topic webhooks are made from reaches merchants.
  it "describes every event core sends to merchants" do
    sources = %w[orders payments funding funds cases onboarding subscriptions invoices]
              .flat_map { Rails.root.glob("../core/packs/#{it}/app/**/*.rb") }.map(&:read)
    sources.each { it.gsub!(/^\s*audit\(.*$/, "") } # kept for staff, never sent
    names = /"((?:order|payment|refund|dispute|payout|hold|merchant|invoice|quote)\.[a-z_]+)"/
    sent = sources.flat_map { |code| code.scan(names) }.flatten.uniq
    sent |= sources.flat_map { |code| code.scan(/News\.event\(@?db, (.+?), (?:record|self)\b/) }.flatten
                   .flat_map { it.scan(/"(\w+)"/) }.flatten.uniq.map { "subscription.#{it}" }
    sent |= ["refund.failed"] # built from the refund's status
    expect(document["x-events"].keys).to match_array(sent)
  end

  # Test events are made from these.
  it "gives every event an example that fits its data" do
    problems = document["x-events"].flat_map do |type, event|
      described_class.strict.schema(event["data"]).validate(event["example"]).map { "#{type}: #{it['error']}" }
    end
    expect(problems).to eq([])
  end

  it "lists the versions the API accepts" do
    expect(document.dig("components", "parameters", "Version", "schema", "enum")).to eq(ApiVersion::VERSIONS)
    expect(document.dig("info", "version")).to eq(ApiVersion::LATEST)
  end
end
