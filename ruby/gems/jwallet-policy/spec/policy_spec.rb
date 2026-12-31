# frozen_string_literal: true

# There are few enough roles, actions and kinds of shop to ask about every
# combination, so what is said here about "nobody" or "always" was tried for all.
RSpec.describe Jwallet::Policy do
  let(:rules) { described_class::Rules.current }
  let(:roles) { described_class::TEAM_ROLES.keys }
  let(:hand_over) { "store.hand_over" } # the one that needs a context
  let(:team_actions) { rules.actions.keys - rules.staff_actions - [hand_over] }

  def may(role, shop_active: true) = team_actions.select { described_class.member(role, shop_active:).may?(it) }

  it "gives each role what it had when this was a table in the code" do
    all = %w[business.view till.sell payments.manage payouts.manage developers.manage customers.manage account.manage team.manage
             billing.manage]
    expect(roles.to_h { [it, described_class.member(it).permissions] }).to eq(
      "OWNER" => [*all, "owners.manage"], "ADMIN" => all,
      "DEVELOPER" => %w[business.view till.sell payments.manage developers.manage],
      "SUPPORT" => %w[business.view till.sell payments.manage customers.manage],
      "VIEWER" => %w[business.view], "MANAGER" => %w[till.sell location.run], "CASHIER" => %w[till.sell]
    )
  end

  it "lets only owners touch owners" do
    expect(described_class.team_roles_that_may("team.change_owner")).to eq(%w[OWNER])
    expect(may("OWNER") - may("ADMIN")).to contain_exactly("owners.manage", "team.change_owner")
  end

  it "lets nobody but owners and admins send money to a bank" do
    expect(described_class.team_roles_that_may("app/payouts#create")).to eq(%w[OWNER ADMIN])
  end

  it "keeps what the shop earns, and giving money back, from cashiers" do
    %w[till/refunds#create till/orders#cancel till/registers#day till.see_amounts v1/balance#show v1/orders#index hear.sales]
      .each { expect(described_class.member("CASHIER").may?(it)).to be(false), it }
    expect(described_class.member("CASHIER").may?("till/sales#create")).to be(true)
  end

  it "never lets anybody do more at a stopped shop, and nothing but look" do
    seeing = rules.actions_by_permission.fetch("business.view") + ["business.view"]
    roles.each do |role|
      expect(may(role, shop_active: false) - may(role, shop_active: true)).to be_empty
      expect(may(role, shop_active: false) - seeing).to be_empty
    end
    expect(%w[MANAGER CASHIER].flat_map { may(it, shop_active: false) }).to be_empty
  end

  it "keeps people to their locations when they hand orders over" do
    cashier = described_class.member("CASHIER", shop_active: true)
    answers = [nil, [], %w[mill], %w[mill harbour]].map { |kept_to| cashier.may?(hand_over, place: "harbour", kept_to:) }
    expect(answers).to eq([true, false, false, true])
    expect(cashier.because(hand_over, place: "harbour", kept_to: [])).to eq(["kept-to-their-locations"])
    expect { cashier.may?(hand_over) }.to raise_error(described_class::Broken, /place/)
  end

  it "lets a role nobody knows do nothing at all" do
    [nil, true, false].each { expect(may("SUPERVISOR", shop_active: it)).to be_empty }
    expect(described_class.member(nil).permissions).to be_empty
    expect(rules.staff_actions.select { described_class.staff("OWNER").may?(it) }).to be_empty
  end

  it "tells our own staff apart from the people on a shop's team" do
    expect(%w[VIEWER OPERATOR ADMIN].map { |role| rules.staff_actions.count { described_class.staff(role).may?(it) } })
      .to eq([0, 7, rules.staff_actions.size])
    expect { described_class.member("OWNER").may?("audit.read") }.to raise_error(described_class::Broken, /Member/)
    expect { described_class.staff("ADMIN").may?("v1/orders#index") }.to raise_error(described_class::Broken, /Staff/)
  end

  it "refuses loudly what it has never heard of, however often it is asked" do
    owner = described_class.member("OWNER")
    2.times { expect { owner.may?("till/refund#create") }.to raise_error(described_class::UnknownAction) }
  end

  it "says which rules decided" do
    expect(described_class.member("MANAGER").because("till/refunds#create")).to eq(["managers-sell-and-run-the-counter"])
    expect(described_class.member("OWNER", shop_active: false).because("v1/orders#create"))
      .to eq(["a-stopped-shop-changes-nothing"])
    expect(described_class.member("CASHIER").because("till/refunds#create")).to be_empty
  end

  it "gives every thread the same answers" do
    expected = roles.map { may(it) }
    found = Array.new(8) { Thread.new { roles.map { may(it) } } }.map(&:value)
    expect(found.uniq).to eq([expected])
  end

  it "has no action that stands in no list, and none that nobody may do" do
    permissions = rules.actions_by_permission
    expect(rules.actions.keys - permissions.keys - permissions.values.flatten).to be_empty
    expect(team_actions.reject { |action| roles.any? { described_class.member(it).may?(action) } }).to be_empty
  end

  it "keeps the page about it up to date" do
    page = File.expand_path("../../../../docs/permissions.md", __dir__)
    expect(described_class::Page.text).to eq(File.read(page)), "run make permissions"
  end
end
