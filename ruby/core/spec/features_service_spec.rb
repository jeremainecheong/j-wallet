# frozen_string_literal: true

require "jwallet/core/server"
require "jwallet/core/feature_command"

RSpec.describe Jwallet::Core::FeaturesService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:shop) { new_merchant }
  let(:operator) { staff("OPERATOR") }

  after { reset_features }

  def staff(role)
    email = "ops-#{SecureRandom.hex(6)}@example.com"
    id = Operators.create(db, email:, name: "Nadia", role:, actor: "spec").fetch("operator_id")
    v1::StaffContext.new(session_token: Operators.open_session(db, operator_id: id, via: "spec").fetch("token"))
  end

  def change(action, key: "invoices", staff: operator, **)
    service.change_feature(v1::ChangeFeatureRequest.new(staff:, key:, action:, **), nil)
  end

  def code(error, code) = raise_error(error) { expect(it.metadata["error-code"]).to eq(code) }
  def missing = service.get_missing_features(v1::GetMissingFeaturesRequest.new(merchant_id: shop), nil).keys.to_a

  it "lists every feature, and says for one shop whether it has it and why" do
    change("SHOP_OFF", merchant_id: shop)
    answer = service.list_features(v1::ListFeaturesRequest.new(staff: operator, merchant_id: shop), nil)
    expect(answer.features.map(&:key)).to eq(Features::Catalog::ALL.map(&:key))
    expect(answer.may_act).to be(true)
    expect(answer.features.find { it.key == "invoices" }).to have_attributes(on: false, because: "shop", shops_off: 1, version: 1)
    expect(answer.features.find { it.key == "deals" }).to have_attributes(on: true, because: "percentage", updated_at_unix: 0)
  end

  it "answers a change with the switch, its shops and its history" do
    page = change("SHOP_OFF", merchant_id: shop, note: "Asked us to")
    expect(page.shops.map { [it.merchant_id, it.enabled] }).to eq([[shop, false]])
    expect(page.changes.first).to have_attributes(action: "SHOP_OFF", by: "Nadia", note: "Asked us to", merchant_id: shop)
  end

  it "tells a shop what it does not have, but not how payments are saved" do
    expect(missing).to be_empty
    change("SHOP_OFF", merchant_id: shop)
    change("SHOP_OFF", key: "shared_payments", merchant_id: shop)
    expect(missing).to eq(%w[invoices])
  end

  it "refuses with codes" do
    page = change("PERCENTAGE", percentage: 50)
    change("STOP")
    expect { change("START", version: page.feature.version) }.to code(GRPC::Aborted, "switch_changed")
    expect { change("STOP", staff: staff("VIEWER")) }.to code(GRPC::PermissionDenied, "role_not_allowed")
    expect { change("STOP", staff: nil) }.to code(GRPC::Unauthenticated, "session_ended")
    expect { change("STOP", key: "teleport") }.to raise_error(GRPC::NotFound)
    expect { change("SHOP_ON", merchant_id: SecureRandom.uuid) }.to raise_error(GRPC::NotFound)
    expect { change("PERCENTAGE", percentage: 101) }.to raise_error(GRPC::InvalidArgument)
  end

  it "tells a shop's own request that the feature is off" do
    change("SHOP_OFF", key: "discounts", merchant_id: shop)
    discount = v1::Discount.new(code: "SPRING", kind: "PERCENT", currency: "USD", percent_bps: 1_000)
    request = v1::CreateDiscountRequest.new(merchant_id: shop, discount:,
                                            idempotency: v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid))
    expect { Jwallet::Core::DiscountsService.new(db:).create_discount(request, nil) }
      .to code(GRPC::FailedPrecondition, "feature_off")
  end

  describe Jwallet::Core::FeatureCommand do
    let(:command) { described_class.new(db) }
    let(:email) { "ops-#{SecureRandom.hex(6)}@example.com" }

    before { Operators.create(db, email:, name: "Nadia", role: "ADMIN", actor: "spec") }

    it "stops a feature, says so, and starts it again" do
      expect(command.call("stop", "deals", email, "Wrong", "totals")).to contain_exactly(/\Adeals +STOPPED/)
      expect(command.call("list")).to include(/\Adeals +STOPPED/, /\Ainvoices +100%/)
      expect(command.call("show", "deals")).to include(/STOP  Nadia  Wrong totals\z/)
      expect(command.call("start", "deals", email)).to contain_exactly(/\Adeals +100%/)
    end

    it "decides about one shop, and about a share of them" do
      expect(command.call("percentage", "deals", "10", email)).to contain_exactly(/10% +0 shops on/)
      expect(command.call("shop", "deals", shop, "on", email)).to contain_exactly(/10% +1 shops on/)
      expect(command.call("show", "deals")).to include(/  on   #{shop}/)
      expect(command.call("shop", "deals", shop, "clear", email)).to contain_exactly(/10% +0 shops on/)
    end

    it "says what to correct" do
      [[], %w[explode deals], ["stop", "teleport", email], %w[stop deals nobody@example.com],
       ["percentage", "deals", "101", email], ["shop", "deals", SecureRandom.uuid, "on", email]].each do |args|
        expect { command.call(*args) }.to raise_error(described_class::Refused)
      end
    end
  end

  describe Jwallet::Core::FeatureWatch do
    it "counts a bug against the feature, and not a refusal or a database that is away" do
      ask = lambda do |error|
        described_class.new.request_response do
          Features.use?("deals", shop)
          raise error
        end
      rescue StandardError
        nil
      end
      6.times { ask.call(GRPC::FailedPrecondition.new("no")) }
      6.times { ask.call(GRPC::Unavailable.new("the database is away")) }
      expect(Features).to be_on("deals", shop)
      5.times { ask.call(NoMethodError.new("a bug")) }
      expect(Features).not_to be_on("deals", shop)
      expect(Features).to be_on("deals", new_merchant)
    end
  end
end
