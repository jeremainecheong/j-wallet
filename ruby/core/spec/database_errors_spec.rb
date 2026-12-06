# frozen_string_literal: true

require "jwallet/core/server"

RSpec.describe Jwallet::Core::DatabaseErrors do
  subject(:interceptor) { described_class.new }

  [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError, Sequel::PoolTimeout].each do |error|
    it "turns #{error} into UNAVAILABLE, so the caller retries with the same key" do
      expect { interceptor.request_response { raise error, "server closed the connection unexpectedly" } }
        .to raise_error(GRPC::Unavailable) { |e| expect(e.metadata).to include("error-code" => "database_unavailable") }
    end
  end

  it "passes answers and other errors through" do
    expect(interceptor.request_response { :answer }).to eq(:answer)
    expect { interceptor.request_response { raise GRPC::NotFound, "nope" } }.to raise_error(GRPC::NotFound)
  end
end
