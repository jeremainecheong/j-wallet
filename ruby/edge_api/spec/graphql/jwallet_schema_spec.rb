# frozen_string_literal: true

require "rails_helper"

RSpec.describe JwalletSchema do
  # schema.graphql is committed for the web client; regenerate it with
  # `bin/rails runner 'File.write("schema.graphql", JwalletSchema.to_definition)'`.
  it "matches the committed schema.graphql" do
    expect(described_class.to_definition).to eq(File.read(File.expand_path("../../schema.graphql", __dir__)))
  end
end
