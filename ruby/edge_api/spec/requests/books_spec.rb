# frozen_string_literal: true

require "rails_helper"

RSpec.describe "The sealed record", type: :request do
  let(:ledger_log) { instance_double(PB::LedgerLogService::Stub) }
  let(:log) do
    PB::LedgerLog.new(origin: "jwallet/books/1", size: 7, checkpoint: "jwallet/books/1\n7\n", public_key: "key",
                      sealed_at_unix: 1_800_000_000,
                      ended: [PB::EndedLedgerLog.new(origin: "jwallet/books/0", reason: "A disk failed.")],
                      publications: [PB::LedgerLogPublication.new(place: "REKOR", size: 5, reference: "24ab")])
  end

  before do
    Rails.cache.clear
    CoreClient.stub!(ledger_log:)
  end

  it "is shown to anyone, and core is asked once for a crowd" do
    allow(ledger_log).to receive(:get_ledger_log).and_return(log)
    2.times { get "/books" }
    expect(json).to include("size" => 7, "public_key" => "a2V5", "sealed_at" => "2027-01-15T08:00:00Z")
    expect(json["ended"]).to match([include("reason" => "A disk failed.")])
    expect(json["publications"]).to match([include("place" => "rekor", "size" => 5)])
    expect(ledger_log).to have_received(:get_ledger_log).once
  end

  it "is missing where no log is kept" do
    allow(ledger_log).to receive(:get_ledger_log).and_raise(GRPC::NotFound.new("nothing"))
    get "/books"
    expect(response).to have_http_status(:not_found)
  end

  it "proves that it only grew" do
    allow(ledger_log).to receive(:get_ledger_log_proof).and_return(PB::LedgerLogProof.new(path: ["\x01".b]))
    get "/books/proof", params: { origin: "jwallet/books/1", earlier: 3, size: 7 }
    expect(json).to eq("path" => ["AQ=="])
    expect(ledger_log).to have_received(:get_ledger_log_proof).with(have_attributes(earlier: 3, size: 7), any_args)
  end

  it "answers nonsense with 404" do
    allow(ledger_log).to receive(:get_ledger_log_proof).and_raise(GRPC::InvalidArgument.new("no"))
    [{}, { earlier: "x", size: 9 }, { earlier: 1, size: 10**30 }].each do |params|
      get("/books/proof", params:)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /v1/orders/:id/receipt" do
    let(:proof) { JSON.parse(File.read(Rails.root.join("../../test/ledger_log/vectors.json"))).fetch("receipt") }

    before { allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: grpc_order)) }

    it "gives a shop the proof for its order, once there is one" do
      allow(ledger_log).to receive(:get_receipt).and_return(PB::Receipt.new, PB::Receipt.new(receipt: proof.to_json))
      Array.new(2) { get("/v1/orders/#{grpc_order.id}/receipt", headers: auth_headers) && json } => [waiting, sealed]
      expect(waiting).to eq("object" => "receipt", "order" => grpc_order.id, "sealed" => false, "proof" => nil)
      expect(sealed).to include("sealed" => true, "proof" => proof)
      expect(ledger_log).to have_received(:get_receipt).with(have_attributes(merchant_id:, buyer_id: ""), any_args).twice
    end
  end
end
