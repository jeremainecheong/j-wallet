#!/usr/bin/env ruby
# frozen_string_literal: true

# Varied traffic for a core that holds test money: a few shops and their customers use most of what jwallet has, a
# little of everything, with refusals and repeated requests among it. For trying new versions on (test/shadow/README.md).
#
#   traffic.rb [SECONDS]      CORE=localhost:50051  PER_SECOND=15 journeys (each is several calls)  SEED=1  SETTLE_SECONDS=0
require "bundler/setup"
require "jwallet_proto"
require "securerandom"

class Traffic
  V1 = Jwallet::Core::V1
  SHOPS = 4
  BUYERS = 16
  PAIRS = 6
  Shop = Struct.new(:id, :items, :link, :plan, :deal, :gift_code, :discount, :register, :sold, :staff)
  Buyer = Struct.new(:id, :wallet, :email, :pot, :subscription)

  attr_reader :calls, :refused

  def initialize(address, seed)
    @address = address
    @rng = Random.new(seed)
    @stubs = {}
    @lock = Mutex.new
    @calls = Hash.new(0)
    @refused = Hash.new(0)
  end

  # Opens the shops and gives the customers money, before anybody looks.
  def prepare
    @buyers = Array.new(BUYERS) { |i| buyer(i) }
    @shops = Array.new(SHOPS) { |i| shop(i) }
    @pairs = Array.new(PAIRS) { |i| [Shop.new(id: call(:Merchants, :CreateMerchant, name: "Quiet Shop #{i}", fee_bps: 250).merchant_id), buyer(i + 2)] }
    @pairs.each { |shop, _| call(:Onboarding, :VerifyForTest, merchant_id: shop.id) }
  end

  def run(seconds, per_second)
    ends = now + seconds
    due = now
    queue = SizedQueue.new(50)
    workers = Array.new(6) { Thread.new { while (journey = queue.pop) do attempt(journey) end } }
    while now < ends
      queue << pick
      due += 1.0 / per_second
      sleep([due - now, 0].max)
    end
    queue.close
    workers.each(&:join)
  end

  private

  JOURNEYS = { buy: 14, look: 10, refund: 4, transfer: 6, till: 8, desk: 8, discount: 5, gift: 3, deal: 3, subscribe: 3, use: 2, save: 5, split: 3,
               link: 4, invoice: 3, report: 3, wrong: 6, again: 5, card: 5, payout: 1, own: 3, rush: 5 }.freeze

  def pick = JOURNEYS.max_by { |_, weight| chance**(1.0 / weight) }.first
  def chance = @lock.synchronize { @rng.rand }
  def one(list) = list[(chance * list.size).floor]
  def between(range) = range.begin + (chance * (range.end - range.begin)).floor

  def attempt(journey)
    __send__(journey, one(@shops), one(@buyers))
  rescue GRPC::BadStatus => e
    @lock.synchronize { @refused["#{journey}: #{e.metadata['error-code'] || e.details[0, 90]}"] += 1 }
  end

  # call(:Orders, :GetOrder, id: "...")
  def call(service, rpc, as: "edge_api", **fields)
    type = V1.const_get(service.end_with?("Service") ? service : "#{service}Service")
    stub = @lock.synchronize { @calls[rpc] += 1 and @stubs[[type, as]] ||= Jwallet::CoreStub.build(type, @address, caller: as) }
    request = type::Service.rpc_descs.fetch(rpc).input
    fields[:idempotency] ||= V1::IdempotencyContext.new(actor: "shadow", key: SecureRandom.uuid) if request.descriptor.lookup("idempotency")
    stub.public_send(GRPC::GenericService.underscore(rpc.to_s), request.new(**fields), deadline: Time.now + 20)
  end

  def usd(amount_minor) = V1::Money.new(amount_minor:, currency: "USD")

  # The thing itself: some calls answer with it, others with a message around it.
  def inside(answer)
    fields = answer.class.descriptor
    fields.lookup("id") || fields.lookup("code") ? answer : fields.find { it.type == :message }.get(answer)
  end

  def buyer(i)
    email = "shadow-#{SecureRandom.hex(4)}-#{i}@example.com"
    code = call(:Buyers, :StartSignIn, email:)
    id = call(:Buyers, :VerifySignIn, sign_in_id: code.sign_in_id, code: code.code).account.buyer_id
    call(:Identity, :SubmitBuyerProfile, buyer_id: id, first_name: "Ada", last_name: "Lowe", country: "US")
    call(:Identity, :VerifyBuyerForTest, buyer_id: id)
    wallet = call(:Wallet, :OpenWallet, owner_id: id, currency: "USD").wallet_id
    call(:Wallet, :FundForTest, wallet_id: wallet, amount: usd(i < 2 ? 900 : 90_000)) # two have little
    Buyer.new(id:, wallet:, email:)
  end

  def shop(i)
    id = call(:Merchants, :CreateMerchant, name: "Shadow Shop #{i}", fee_bps: [0, 175, 290, 333][i % 4]).merchant_id
    call(:Onboarding, :VerifyForTest, merchant_id: id)
    items = [["Mug", 1_250], ["Tea", 375], ["Vase", 2_899]].map do |name, price_minor|
      call(:Till, :SaveTillItem, merchant_id: id, name:, price_minor:)
    end
    items = items.map { inside(it).id }
    program = [{ kind: "CASHBACK", percent_bps: 500 }, { kind: "STAMPS", every: 3, reward_amount_minor: 200, min_purchase_minor: 100 }][i % 2]
    program = V1::RewardProgram.new(currency: "USD", expiry_months: 6, **program)
    call(:Rewards, :SetRewardProgram, merchant_id: id, actor: "user:1", program:)
    link = inside(call(:PaymentLinks, :CreatePaymentLink, merchant_id: id, title: "Print", pricing: :PAYMENT_LINK_PRICING_FIXED, currency: "USD",
                                                          amount_minor: 1_900))
    plan = inside(call(:Subscriptions, :CreateSubscriptionPlan, merchant_id: id, name: "Coffee club", price: usd(1_200), period_unit: "MONTH", period_count: 1,
                                                                includes: "Coffee", includes_count: 8, includes_every: "PERIOD"))
    deal = inside(call(:Deals, :CreateDeal, merchant_id: id, price: usd(5_000), value: usd(5_500)))
    call(:GiftCards, :SetGiftShop, merchant_id: id, enabled: true)
    gift = inside(call(:GiftCards, :GetGiftShop, merchant_id: id)).code
    discount = V1::Discount.new(code: "SAVE#{i}0", kind: "PERCENT", currency: "USD", percent_bps: 1_250)
    call(:Discounts, :CreateDiscount, merchant_id: id, discount:)
    Shop.new(id:, items:, link:, plan:, deal:, gift_code: gift, discount: discount.code, sold: [])
  end

  # -- what people do -----------------------------------------------------------------------------------------------

  def order(shop, amount = between(120..4_000))
    call(:Orders, :CreateOrder, merchant_id: shop.id, intent: :ORDER_INTENT_CAPTURE, amount: usd(amount), merchant_reference: "Order").order
  end

  def pay(order, buyer, shop = nil, **)
    call(:Orders, :PayWithWallet, order_id: order.id, wallet_id: buyer.wallet, **).tap { shop.sold.push(it.order).shift(shop.sold.size / 40) if shop }
  end

  def buy(shop, buyer)
    order = order(shop)
    call(:Orders, :GetOrder, id: order.id)
    reward = call(:Rewards, :GetOrderReward, order_id: order.id, buyer_id: buyer.id)
    usable = reward.usable_minor
    # Brought back at once, now and then: then the reward that paid for a part has to come back too.
    back = usable.positive? && chance < 0.3
    pay(order, buyer, back ? nil : shop, reward_minor: usable)
    call(:Rewards, :GetEarnedReward, order_id: order.id, buyer_id: buyer.id)
    call(:Refunds, :CreateRefund, order_id: order.id, amount: order.amount, reason: "Changed their mind") if back
  end

  # Customers and shops that have nothing to do with each other, all paying in the same moment.
  def rush(_shop, _buyer)
    @pairs.map { |shop, buyer| [order(shop), buyer] }.map { |order, buyer| Thread.new { pay(order, buyer) } }.each(&:join)
  end

  def look(_shop, buyer)
    call(:Wallet, :GetBalance, wallet_id: buyer.wallet)
    call(:Wallet, :ListActivity, wallet_id: buyer.wallet, limit: 10)
    call(:Wallet, :ListStatements, wallet_id: buyer.wallet, time_zone: "UTC", months: 3)
    call(:Spending, :GetSpending, wallet_id: buyer.wallet, time_zone: "UTC", months: 3)
    call(:Rewards, :ListBuyerRewards, buyer_id: buyer.id)
    call(:Prepaid, :ListCredits, buyer_id: buyer.id, currency: "USD")
    call(:Subscriptions, :ListBuyerSubscriptions, buyer_id: buyer.id)
    call(:Buyers, :GetBuyerAccount, buyer_id: buyer.id)
  end

  def refund(shop, buyer)
    sold = one(shop.sold) or return buy(shop, buyer)
    part = chance < 0.5 ? sold.amount.amount_minor : between(50..sold.amount.amount_minor)
    call(:Refunds, :CreateRefund, order_id: sold.id, amount: usd(part), reason: "Did not fit")
    call(:Refunds, :ListRefunds, order_id: sold.id)
    call(:Orders, :GetOrder, id: sold.id)
  end

  def transfer(_shop, buyer)
    call(:Wallet, :Transfer, from_wallet_id: buyer.wallet, to_wallet_id: (@buyers - [buyer]).then { one(it) }.wallet, amount: usd(between(100..3_000)))
  end

  def till(shop, buyer)
    lines = Array.new(between(1..4)) { V1::TillSaleLine.new(item_id: one(shop.items), quantity: between(1..3)) }
    prices = call(:Till, :GetTill, merchant_id: shop.id).items.to_h { [it.id, it.price.amount_minor] }
    subtotal_minor = lines.sum { prices.fetch(it.item_id) * it.quantity }
    sale = inside(call(:Till, :CreateTillSale, merchant_id: shop.id, lines:, subtotal_minor:))
    return call(:Till, :CancelTillSale, merchant_id: shop.id, id: sale.id) if chance < 0.15

    call(:Till, :ResolveTillSale, code: sale.code)
    pay(call(:Till, :OpenTillOrder, code: sale.code, total_minor: sale.total.amount_minor).order, buyer, shop)
    call(:Till, :GetTillSale, merchant_id: shop.id, id: sale.id)
  end

  def desk(shop, _buyer)
    call(:Orders, :ListOrders, merchant_id: shop.id, limit: 20)
    call(:Funds, :GetMerchantBalances, merchant_id: shop.id, currency: "USD")
    call(:Payouts, :ListPayouts, merchant_id: shop.id, limit: 10)
    call(:Payouts, :GetPayoutOptions, merchant_id: shop.id, currency: "USD")
    call(:Till, :ListTillSales, merchant_id: shop.id, limit: 20)
    call(:Discounts, :ListDiscounts, merchant_id: shop.id)
    call(:Rewards, :GetRewards, merchant_id: shop.id)
    call(:Deals, :ListDeals, merchant_id: shop.id)
    call(:Subscriptions, :GetSubscriptionResults, merchant_id: shop.id)
    call(:PaymentLinks, :ListPaymentLinks, merchant_id: shop.id, limit: 10)
    call(:Customers, :ListCustomers, merchant_id: shop.id, limit: 20)
  end

  def discount(shop, buyer)
    order = order(shop)
    call(:Discounts, :ApplyDiscount, order_id: order.id, code: shop.discount, buyer_id: buyer.id)
    call(:Discounts, :RemoveDiscount, order_id: order.id) if chance < 0.3
    pay(order, buyer, shop)
    call(:Orders, :GetOrder, id: order.id)
  end

  def gift(shop, buyer)
    order = call(:GiftCards, :BuyGiftCard, shop_code: shop.gift_code, amount_minor: 2_000, from_name: "Ada", to_name: "Max", buyer_id: buyer.id).order
    pay(order, buyer)
    card = inside(call(:GiftCards, :GetSoldGiftCard, order_id: order.id))
    bought = order(shop, 1_500)
    call(:GiftCards, :UseGiftCard, order_id: bought.id, code: card.code)
    call(:Prepaid, :PayWithPrepaid, order_id: bought.id, expected_minor: 1_500)
    call(:GiftCards, :GetGiftCard, code: card.code)
    call(:GiftCards, :GetGiftResults, merchant_id: shop.id)
  end

  def deal(shop, buyer)
    pay(call(:Deals, :BuyDeal, deal_id: shop.deal.id, buyer_id: buyer.id).order, buyer)
    order = order(shop, 1_000)
    call(:Prepaid, :UsePrepaid, order_id: order.id, buyer_id: buyer.id, use: true)
    call(:Prepaid, :PayWithPrepaid, order_id: order.id, expected_minor: 1_000, buyer_id: buyer.id)
    call(:Deals, :ListBuyerShops, buyer_id: buyer.id)
  end

  def subscribe(shop, buyer)
    call(:Subscriptions, :GetSubscriptionOffer, code: shop.plan.code, buyer_id: buyer.id)
    buyer.subscription = call(:Subscriptions, :StartSubscription, plan_id: shop.plan.id, buyer_id: buyer.id, pay_with: "WALLET", due_today_minor: 1_200).subscription
    call(:Subscriptions, :ListSubscriptions, merchant_id: shop.id, limit: 10)
  end

  def use(shop, buyer)
    mine = buyer.subscription or return subscribe(shop, buyer)
    call(:Subscriptions, :UseSubscription, id: mine.id, buyer_id: buyer.id)
    call(:Subscriptions, :GetSubscription, id: mine.id, buyer_id: buyer.id)
  end

  def save(_shop, buyer)
    buyer.pot ||= inside(call(:Savings, :CreatePot, wallet_id: buyer.wallet, name: "Trip", goal_minor: 50_000, first_minor: 500))
    call(:Savings, :MovePotMoney, wallet_id: buyer.wallet, pot_id: buyer.pot.id, amount: usd(between(50..900)), out: chance < 0.4)
    call(:Savings, :ListPots, wallet_id: buyer.wallet)
    moves = call(:Savings, :GetPot, wallet_id: buyer.wallet, pot_id: buyer.pot.id, limit: 3)
    call(:Savings, :GetPot, wallet_id: buyer.wallet, pot_id: buyer.pot.id, limit: 3, cursor: moves.next_cursor) unless moves.next_cursor.empty?
  end

  def split(_shop, buyer)
    friend = one(@buyers - [buyer])
    call(:MoneyRequests, :CreateAsk, requester_id: buyer.id, total: usd(1_800), own_share_minor: 900,
                                     shares: [V1::ShareInput.new(email: friend.email, amount_minor: 900)], note: "Dinner")
    asked = call(:MoneyRequests, :ListIncoming, buyer_id: friend.id).requests.first or return
    chance < 0.7 ? call(:MoneyRequests, :PayMoneyRequest, id: asked.id, buyer_id: friend.id) : call(:MoneyRequests, :DeclineMoneyRequest, id: asked.id)
    call(:MoneyRequests, :ListAsks, requester_id: buyer.id, limit: 5)
  end

  def link(shop, buyer)
    call(:PaymentLinks, :ResolvePaymentLink, code: shop.link.code)
    pay(call(:PaymentLinks, :OpenPaymentLinkOrder, code: shop.link.code, amount_minor: 1_900).order, buyer, shop)
    call(:PaymentLinks, :GetPaymentLink, merchant_id: shop.id, id: shop.link.id)
  end

  def invoice(shop, buyer)
    lines = [V1::InvoiceLine.new(name: "Flowers", quantity: "3", price_minor: 799), V1::InvoiceLine.new(name: "Work", quantity: "1.5", price_minor: 2_333)]
    draft = V1::InvoiceDraft.new(customer_name: "Max", customer_email: buyer.email, due_on: (Date.today + 14).iso8601, due_days: 14, lines:)
    made = inside(call(:Invoices, :CreateInvoice, merchant_id: shop.id, kind: :INVOICE_KIND_INVOICE, draft:))
    call(:Invoices, :RecordInvoicePayment, merchant_id: shop.id, id: made.id, amount_minor: 100, method: "CASH", paid_on: Date.today.iso8601) if chance < 0.2
    call(:Invoices, :ListInvoices, merchant_id: shop.id, kind: :INVOICE_KIND_INVOICE, limit: 10)
    call(:Invoices, :GetInvoiceSummary, merchant_id: shop.id)
  end

  def report(shop, _buyer)
    month = { from: (Date.today - 20).iso8601, to: Date.today.iso8601, currency: "USD" }
    call(:Reports, :GetSalesReport, merchant_id: shop.id, **month)
    call(:Reports, :GetStatement, merchant_id: shop.id, **month)
    call(:Reports, :GetJournal, merchant_id: shop.id, **month)
  end

  # Too much, not there, not theirs.
  def wrong(shop, buyer)
    case between(0..6)
    when 0 then pay(order(shop, 400_000), buyer)
    when 1 then call(:Orders, :GetOrder, id: SecureRandom.uuid)
    when 2 then call(:Discounts, :ApplyDiscount, order_id: order(shop).id, code: "NOPE", buyer_id: buyer.id)
    when 3 then call(:Orders, :CreateOrder, merchant_id: shop.id, intent: :ORDER_INTENT_CAPTURE, amount: usd(-5))
    when 4 then call(:Wallet, :Transfer, from_wallet_id: buyer.wallet, to_wallet_id: buyer.wallet, amount: usd(100))
    else
      sold = one(shop.sold) or return
      call(:Refunds, :CreateRefund, order_id: sold.id, amount: usd(sold.amount.amount_minor + 1), reason: "More")
    end
  end

  # The answer was lost, so the same request comes again; then the key is used for something else.
  def again(shop, buyer)
    order = order(shop)
    idempotency = V1::IdempotencyContext.new(actor: "shadow", key: SecureRandom.uuid)
    2.times { pay(order, buyer, idempotency:) }
    pay(order(shop), buyer, idempotency:)
  end

  # Paying by card, up to what Stripe is asked. No Stripe answers here.
  def card(shop, buyer)
    order = order(shop)
    started = call(:CardPayments, :StartCardPayment, order_id: order.id, stripe_payment_method_id: "pm_card_visa", buyer_id: buyer.id).attempt
    call(:CardPayments, :GetCardPayment, attempt_id: started.attempt_id)
    call(:CardPayments, :FailCardPayment, as: "orchestrator", attempt_id: started.attempt_id, code: "card_declined", message: "The card was declined.")
    call(:Orders, :GetOrder, id: order.id)
  end

  def payout(_shop, _buyer) = call(:Funds, :RunReleases, as: "orchestrator", currency: "USD", settle_delay_seconds: Integer(ENV.fetch("SETTLE_SECONDS", "0")), max_seconds: 10)

  # Somebody new, and a look at who they are.
  def own(_shop, _buyer)
    new = buyer(2)
    call(:Buyers, :GetBuyerAccount, buyer_id: new.id)
    call(:Identity, :GetBuyerIdentity, buyer_id: new.id)
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  require "date"
  traffic = Traffic.new(ENV.fetch("CORE", "localhost:50051"), Integer(ENV.fetch("SEED", "1")))
  traffic.prepare
  puts "the shops are open"
  traffic.run(Float(ARGV[0] || 60), Float(ENV.fetch("PER_SECOND", "15")))
  puts "#{traffic.calls.values.sum} calls of #{traffic.calls.size} kinds. Refused: #{traffic.refused.sort_by { |_, n| -n }.to_h}"
end
