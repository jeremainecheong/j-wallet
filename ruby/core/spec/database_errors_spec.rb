# frozen_string_literal: true

require "pg"
require "jwallet/core/server"

RSpec.describe Jwallet::Core::DatabaseErrors do
  subject(:interceptor) { described_class.new }

  [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError, Sequel::PoolTimeout].each do |error|
    it "turns #{error} into UNAVAILABLE, so the caller retries with the same key" do
      expect { interceptor.request_response { raise error, "server closed the connection unexpectedly" } }
        .to raise_error(GRPC::Unavailable) { |e| expect(e.metadata).to include("error-code" => "database_unavailable") }
    end
  end

  def failing(state)
    result = instance_double(PG::Result, error_field: state)
    error = Sequel::DatabaseError.new("ERROR").tap { it.wrapped_exception = PG::Error.new("ERROR") }
    allow(error.wrapped_exception).to receive(:result).and_return(result)
    -> { interceptor.request_response { raise error } }
  end

  it "does the same when a server leaves the cluster or loses sight of a commit" do
    expect(&failing("57P01")).to raise_error(GRPC::Unavailable)
    expect(&failing("40003")).to raise_error(GRPC::Unavailable)
    expect(&failing("23505")).to raise_error(Sequel::DatabaseError)
    expect { interceptor.request_response { raise Sequel::DatabaseError, "no cause" } }.to raise_error(Sequel::DatabaseError)
  end

  it "does the same while the clock of a server is wrong" do
    error = "PG::InternalError: ERROR:  remote wall time is too far ahead (3.364353317s) to be trustworthy"
    expect { interceptor.request_response { raise Sequel::DatabaseError, error } }.to raise_error(GRPC::Unavailable)
  end

  describe "running a call again" do
    let(:lost) { Sequel::DatabaseDisconnectError.new("server closed the connection unexpectedly") }

    before { stub_const("#{described_class}::TRIES", [0, 0, 0]) }

    def runs(request, name, failures:)
      count = 0
      answer = interceptor.request_response(request:, method: Struct.new(:name).new(name)) do
        (count += 1) <= failures ? raise(lost) : :answer
      end
      [answer, count]
    end

    it "does so when that cannot do anything twice" do
      expect(runs(Jwallet::Core::V1::GetBalanceRequest.new, :get_balance, failures: 1)).to eq([:answer, 2])
      expect(runs(Jwallet::Core::V1::TransferRequest.new, :transfer, failures: 3)).to eq([:answer, 4])
      expect { runs(Jwallet::Core::V1::TransferRequest.new, :transfer, failures: 4) }.to raise_error(GRPC::Unavailable)
    end

    it "does not otherwise" do
      expect { runs(Object.new, :start_sign_in, failures: 1) }.to raise_error(GRPC::Unavailable)
    end
  end

  it "passes answers and other errors through" do
    expect(interceptor.request_response { :answer }).to eq(:answer)
    expect { interceptor.request_response { raise GRPC::NotFound, "nope" } }.to raise_error(GRPC::NotFound)
  end
end
