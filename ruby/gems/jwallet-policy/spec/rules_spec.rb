# frozen_string_literal: true

RSpec.describe Jwallet::Policy::Rules do
  let(:schema) { described_class.read("actions.cedarschema") }

  def person(kind, role, groups, rules)
    place = kind == "Staff" ? { type: "Console", id: "x" } : { type: "Merchant", id: "x", attrs: { active: true } }
    Jwallet::Policy::Person.new(kind, kind == "Staff" ? "StaffRole" : "Role", role, groups, place, rules:)
  end

  def stopped(role, groups, rules)
    Jwallet::Policy::Person.new("Member", "Role", role, groups, { type: "Merchant", id: "x", attrs: { active: false } }, rules:)
  end

  # Everything that can be asked, answered with some set of rules.
  def answers(rules)
    team = rules.actions.keys - rules.staff_actions - ["store.hand_over"]
    members = Jwallet::Policy::TEAM_ROLES.flat_map { |role, groups| [person("Member", role, groups, rules), stopped(role, groups, rules)] }
    staff = Jwallet::Policy::STAFF_ROLES.map { |role, groups| person("Staff", role, groups, rules) }
    members.map { |one| team.map { one.may?(it) } } + staff.map { |one| rules.staff_actions.map { one.may?(it) } } +
      members.map { it.may?("store.hand_over", place: "harbour", kept_to: %w[mill]) }
  end

  # A rule that could go without anybody noticing is either useless or untested.
  it "needs every one of its rules" do
    rules = described_class.current
    whole = answers(rules)
    expect(rules.ids.select { answers(rules.without(it)) == whole }).to be_empty
  end

  it "does not start with rules that make no sense" do
    { "permit (principal" => /unexpected/,
      'permit (principal in Role::"OWNER", action, resource);' => /no @id/,
      '@id("a") permit (principal, action == Action::"till/refund#create", resource);' => /unrecognized action/,
      '@id("a") permit (principal, action, resource is Merchant) when { resource.open };' => /attribute `open`/,
      '@id("a") permit (principal is Member, action, resource is Console);' => /./,
      '@id("a") permit (principal, action, resource); @id("a") forbid (principal, action, resource);' => /./ }
      .each do |policies, why|
        expect { described_class.new(schema:, policies:) }.to raise_error(Jwallet::Policy::Broken, why), policies
      end
    expect { described_class.new(schema: "action x appliesTo", policies: "") }.to raise_error(Jwallet::Policy::Broken)
  end

  # Cedar passes over a rule that fails while it is evaluated. For a forbid
  # that would mean yes.
  it "refuses to answer when a rule fails, instead of leaving it out" do
    broken = described_class.new(schema:, policies: <<~CEDAR)
      @id("yes") permit (principal is Staff, action, resource);
      @id("fails") forbid (principal is Staff, action, resource) when { 9223372036854775807 + 1 > 0 };
    CEDAR
    admin = person("Staff", "ADMIN", [], broken)
    2.times { expect { admin.may?("audit.read") }.to raise_error(Jwallet::Policy::Broken, /overflow/) }
  end
end
