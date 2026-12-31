# frozen_string_literal: true

require "jwallet/shared"
require "sequel/adapters/mock"
require "tempfile"
require_relative "support/fake_vault"

# With a Vault and a database of its own making. The real ones are in test/vault/run.sh (make login-drill).
RSpec.describe Jwallet::Shared::DbLogin do
  let(:vault) { FakeVault.new }
  let(:token_file) { Tempfile.new.tap { |file| file.write(FakeVault.pod_token("core")) && file.flush } }
  let(:sleeps) { Queue.new }
  let(:wake) { Queue.new }
  # The thread that replaces the login sleeps until the example says so.
  let(:login) do
    described_class.new(vault.address, token_file: token_file.path, sleeper: lambda { |seconds|
      sleeps << seconds
      wake.pop
    })
  end

  after do
    login.give_back
    vault.stop
  end

  def eventually
    deadline = Time.now + 5
    sleep 0.01 until yield || Time.now > deadline
    expect(yield).to be_truthy
  end

  it "shows the token of its pod, and gets a user of its own" do
    expect(login.current).to have_attributes(user: "core-1", password: "secret-1")
    expect(JSON.parse(vault.asked.first[:body])).to eq("role" => "core", "jwt" => FakeVault.pod_token("core"))
    expect(vault.asked.last).to include(path: "/v1/database/creds/core", token: "token-1")
  end

  it "tells somebody who begins to listen late of the login there is" do
    allow(described_class).to receive(:new).and_return(login)
    stub_const("ENV", ENV.to_h.merge("VAULT_ADDR" => vault.address))
    allow(described_class).to receive(:at_exit)
    described_class.of_process.current
    heard = []
    described_class.listener = double(replaced: nil).tap { |ear| allow(ear).to receive(:replaced) { heard << it.user } }
    expect(heard).to eq(["core-1"])
  ensure
    described_class.listener = nil
    described_class.instance_variable_set(:@of_process, nil)
  end

  it "asks once, however many threads want it at the same time" do
    users = Array.new(8) { Thread.new { login.current.user } }.map(&:value)
    expect(users.uniq).to eq(["core-1"])
    expect(vault.users).to eq(1)
  end

  it "never shows the password when it is printed" do
    expect("#{login.current} #{login.current.inspect}").not_to include("secret-1")
  end

  it "replaces the login about halfway, long before it ends" do
    login.current
    expect(sleeps.pop).to be_between(3600 * 0.44, 3600 * 0.55)
    wake << :up
    eventually { login.current.user == "core-2" }
    expect(login.current?("core-1")).to be(false)
  end

  it "keeps the login it has while Vault is away, and goes on asking" do
    login.current
    sleeps.pop
    vault.away = true
    wake << :up
    waits = Array.new(5) do
      # Between two tries it sleeps until the time to replace it, which is over in real life but not here.
      wait = sleeps.pop
      wake << :up
      sleeps.pop.tap { wake << :up } if wait > 5
      wait
    end
    expect(waits.reject { it > 5 }).to all(be <= described_class::LONGEST_WAIT)
    expect(login.current.user).to eq("core-1")
    vault.away = false
    eventually do
      wake << :up
      login.current.user == "core-2"
    end
  end

  it "gets a new one at once when the database refuses the user, but only for the user it has" do
    login.current
    login.refused("core-0")
    expect(vault.users).to eq(1)
    login.refused("core-1")
    expect(login.current.user).to eq("core-2")
  end

  it "says that Vault is away to whoever starts without a login" do
    vault.away = true
    expect { login.current }.to raise_error(described_class::Error, /503/)
    vault.away = false
    expect(login.current.user).to eq("core-1")
  end

  it "gives back this login and the one before, so that the database drops both users" do
    login.current
    login.refused("core-1")
    login.give_back
    expect(vault.given_back).to contain_exactly("token-1", "token-2")
  end

  it "works as the role of its user, which it asks for once" do
    conn = double("connection", user: "core-1") # rubocop:disable RSpec/VerifiedDoubles
    allow(conn).to receive(:escape_identifier) { %("#{it}") }
    allow(conn).to receive(:exec).and_return([{ "role_name" => "ruby_core" }])
    2.times { login.take_role(conn) }
    expect(conn).to have_received(:exec).with(described_class::ROLE).once
    expect(conn).to have_received(:exec).with('SET ROLE "ruby_core"').twice
  end

  describe "a connection pool" do
    let(:closed) { [] }
    # {user => what the database says}
    let(:gone) { {} }
    let(:db) do
      closed = self.closed
      gone = self.gone
      connections = Struct.new(:user)
      kind = Class.new(Sequel::Mock::Database) do
        define_method(:connect) do |server|
          user = server_opts(server)[:user]
          raise Sequel::DatabaseConnectionError, gone[user] if gone.key?(user)

          connections.new(user)
        end
        define_method(:disconnect_connection) { |connection| closed << connection.user }
      end
      described_class.watch(
        kind.new(max_connections: 2, test: false, **described_class.options(login).slice(:connect_opts_proc)), login
      )
    end

    def user = db.synchronize(&:user)

    it "connects as the user from Vault, and closes connections of the one before between transactions" do
      expect([user, user]).to eq(%w[core-1 core-1])
      expect(db.pool.size).to eq(1)
      db.synchronize do |held|
        login.refused("core-1")
        expect(db.synchronize(&:user)).to eq(held.user) # the transaction that is open goes on
      end
      expect(user).to eq("core-2")
      expect(closed).to eq(["core-1"])
    end

    ["password authentication failed for user core-1", "core-1 does not have login privilege"].each do |refusal|
      it "asks Vault for another when the database says: #{refusal}" do
        gone["core-1"] = refusal
        expect(user).to eq("core-2")
      end
    end

    it "gives up when the next user is refused too" do
      %w[core-1 core-2].each { gone[it] = "password authentication failed for user #{it}" }
      expect { user }.to raise_error(Sequel::DatabaseConnectionError)
      expect(vault.users).to eq(2)
    end

    it "treats a user that was dropped while it worked as a lost connection" do
      dropped = 'ERROR: role core-1 was concurrently dropped: role/user "core-1" does not exist'
      expect(db.send(:disconnect_error?, RuntimeError.new(dropped), {})).to be(true)
      expect(db.send(:disconnect_error?, RuntimeError.new("duplicate key value"), {})).to be_falsey
    end
  end

  describe "without a Vault, or for a database that has nothing to do with it" do
    it "leaves everything as it was" do
      expect(described_class.of_process).to be_nil
      expect(described_class.options(nil)).to eq({})
      plain = Sequel.mock
      expect(described_class.watch(plain, nil)).to be(plain)
      expect(described_class.current?(plain, Object.new)).to be(true)
    end

    it "is not used for a URL with a password" do
      allow(described_class).to receive(:of_process).and_return(login)
      allow(Sequel).to receive(:connect).and_return(*Array.new(2) { Sequel.mock(host: "postgres") })
      allow_any_instance_of(Sequel::Mock::Database).to receive(:add_conversion_proc) # rubocop:disable RSpec/AnyInstance
      Jwallet::Shared::Db.connect("postgresql://somebody:theirs@elsewhere:26257/jwallet")
      expect(Sequel).to have_received(:connect).with(anything, hash_excluding(:connect_opts_proc))
      Jwallet::Shared::Db.connect("postgresql://ruby_core@cockroach:26257/jwallet")
      expect(Sequel).to have_received(:connect).with(anything, hash_including(:connect_opts_proc))
    end
  end
end
