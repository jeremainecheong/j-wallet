import { HttpClient, pages, type ClientOptions, type RequestOptions } from "./http.ts";
import type * as T from "./types.ts";
import { constructEvent, generateTestHeader } from "./webhooks.ts";

export * from "./errors.ts";
export * from "./types.ts";
export { API_VERSION, LIBRARY_VERSION, type ClientOptions, type RequestOptions } from "./http.ts";
export { constructEvent, generateTestHeader, type VerifyOptions } from "./webhooks.ts";

export interface ListParams {
  /** How many to return per page, 1 to 100. */
  limit?: number;
  /** The last id of the previous page. */
  starting_after?: string;
}

export interface OrderListParams extends ListParams {
  /** Only orders made from this payment link. */
  payment_link?: string;
}

export interface DeliveryListParams extends ListParams {
  /** Only deliveries in this state. */
  status?: T.WebhookDelivery["status"];
}

export interface SubscriptionListParams extends ListParams {
  /** Only subscriptions in this state. */
  status?: T.Subscription["status"];
  /** Only subscriptions to this plan. */
  plan?: string;
}

type PageSize = Pick<ListParams, "limit">;

/**
 * The J-Wallet API.
 *
 *     const jwallet = new JWallet({ apiKey: process.env.JWALLET_API_KEY });
 *     const order = await jwallet.orders.create({ amount: 4200, currency: "usd" });
 *
 * Use it on your server only: the API key must never reach a browser.
 */
export class JWallet {
  readonly orders: Orders;
  readonly paymentLinks: PaymentLinks;
  readonly subscriptionPlans: SubscriptionPlans;
  readonly subscriptions: Subscriptions;
  readonly invoices: Invoices;
  readonly refunds: Refunds;
  readonly balance: Balance;
  readonly holds: Holds;
  readonly payouts: Payouts;
  readonly disputes: Disputes;
  readonly account: Account;
  readonly webhookEndpoints: WebhookEndpoints;
  /** Checking the webhooks J-Wallet sends you. Needs no API key: constructEvent can also be imported on its own. */
  readonly webhooks = { constructEvent, generateTestHeader };

  constructor(options: ClientOptions = {}) {
    const http = new HttpClient(options);
    this.orders = new Orders(http);
    this.paymentLinks = new PaymentLinks(http);
    this.subscriptionPlans = new SubscriptionPlans(http);
    this.subscriptions = new Subscriptions(http);
    this.invoices = new Invoices(http);
    this.refunds = new Refunds(http);
    this.balance = new Balance(http);
    this.holds = new Holds(http);
    this.payouts = new Payouts(http);
    this.disputes = new Disputes(http);
    this.account = new Account(http);
    this.webhookEndpoints = new WebhookEndpoints(http);
  }
}

class Resource {
  protected readonly http: HttpClient;
  constructor(http: HttpClient) {
    this.http = http;
  }
}

/** Ids go into the path, so an empty one would silently call a different endpoint. */
function segment(id: string): string {
  if (!id) throw new TypeError("An id is required");
  return encodeURIComponent(id);
}

export class Orders extends Resource {
  create(params: T.OrderCreateParams, options?: RequestOptions): Promise<T.Order> {
    return this.http.post("/v1/orders", params, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.Order> {
    return this.http.get(`/v1/orders/${segment(id)}`, {}, options);
  }
  /** One page, newest first. */
  list(params: OrderListParams = {}, options?: RequestOptions): Promise<T.OrderList> {
    return this.http.get("/v1/orders", params, options);
  }
  /** Every order, fetching pages as you go: `for await (const order of jwallet.orders.listAll())`. */
  listAll(params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.Order, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (order) => order.id);
  }
  /** Pays the order by card from your server, instead of hosted checkout. */
  confirm(id: string, params: T.OrderConfirmParams, options?: RequestOptions): Promise<T.CardPayment> {
    return this.http.post(`/v1/orders/${segment(id)}/confirm`, params, options);
  }
  /** Takes the money of an authorized order. */
  capture(id: string, options?: RequestOptions): Promise<T.CardPayment> {
    return this.http.post(`/v1/orders/${segment(id)}/capture`, {}, options);
  }
  /** Releases an authorized order without charging the buyer. */
  void(id: string, options?: RequestOptions): Promise<T.CardPayment> {
    return this.http.post(`/v1/orders/${segment(id)}/void`, {}, options);
  }
  retrieveCardPayment(id: string, options?: RequestOptions): Promise<T.CardPayment> {
    return this.http.get(`/v1/orders/${segment(id)}/card_payment`, {}, options);
  }
  // Proof that the order is in the sealed record, to check without us.
  retrieveReceipt(id: string, options?: RequestOptions): Promise<T.Receipt> {
    return this.http.get(`/v1/orders/${segment(id)}/receipt`, {}, options);
  }
}

export class PaymentLinks extends Resource {
  create(params: T.PaymentLinkCreateParams, options?: RequestOptions): Promise<T.PaymentLink> {
    return this.http.post("/v1/payment_links", params, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.PaymentLink> {
    return this.http.get(`/v1/payment_links/${segment(id)}`, {}, options);
  }
  /** One page, newest first. */
  list(params: ListParams = {}, options?: RequestOptions): Promise<T.PaymentLinkList> {
    return this.http.get("/v1/payment_links", params, options);
  }
  listAll(params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.PaymentLink, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (link) => link.id);
  }
  /** Changes only what you pass. The price cannot be changed. */
  update(id: string, params: T.PaymentLinkUpdateParams, options?: RequestOptions): Promise<T.PaymentLink> {
    return this.http.post(`/v1/payment_links/${segment(id)}`, params, options);
  }
}

export class SubscriptionPlans extends Resource {
  create(params: T.SubscriptionPlanCreateParams, options?: RequestOptions): Promise<T.SubscriptionPlan> {
    return this.http.post("/v1/subscription_plans", params, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.SubscriptionPlan> {
    return this.http.get(`/v1/subscription_plans/${segment(id)}`, {}, options);
  }
  /** One page, newest first. */
  list(params: ListParams = {}, options?: RequestOptions): Promise<T.SubscriptionPlanList> {
    return this.http.get("/v1/subscription_plans", params, options);
  }
  listAll(params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.SubscriptionPlan, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (plan) => plan.id);
  }
  /** Changes only what you pass. The price, period and trial cannot be changed. */
  update(id: string, params: T.SubscriptionPlanUpdateParams, options?: RequestOptions): Promise<T.SubscriptionPlan> {
    return this.http.post(`/v1/subscription_plans/${segment(id)}`, params, options);
  }
}

/** Customers begin a subscription on the plan's page, so there is no create. */
export class Subscriptions extends Resource {
  retrieve(id: string, options?: RequestOptions): Promise<T.Subscription> {
    return this.http.get(`/v1/subscriptions/${segment(id)}`, {}, options);
  }
  /** One page, newest first. */
  list(params: SubscriptionListParams = {}, options?: RequestOptions): Promise<T.SubscriptionList> {
    return this.http.get("/v1/subscriptions", params, options);
  }
  listAll(
    params: Omit<SubscriptionListParams, "starting_after"> = {},
    options?: RequestOptions,
  ): AsyncGenerator<T.Subscription, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (one) => one.id);
  }
  /** The last 24 payments. Refund one through its order. */
  listPayments(id: string, options?: RequestOptions): Promise<T.SubscriptionPaymentList> {
    return this.http.get(`/v1/subscriptions/${segment(id)}/payments`, {}, options);
  }
  /** The last 30 times something the plan includes was used. */
  listUses(id: string, options?: RequestOptions): Promise<T.SubscriptionUseList> {
    return this.http.get(`/v1/subscriptions/${segment(id)}/uses`, {}, options);
  }
  /** Uses one of what the plan includes, such as today's class. */
  use(id: string, options?: RequestOptions): Promise<T.SubscriptionUse> {
    return this.http.post(`/v1/subscriptions/${segment(id)}/use`, {}, options);
  }
  /** Ends it when the period that was paid for is over, or at once. */
  cancel(id: string, params: T.SubscriptionCancelParams = {}, options?: RequestOptions): Promise<T.Subscription> {
    return this.http.post(`/v1/subscriptions/${segment(id)}/cancel`, params, options);
  }
  /** From the end of the period, for so many months, or until you resume it. */
  pause(id: string, params: T.SubscriptionPauseParams = {}, options?: RequestOptions): Promise<T.Subscription> {
    return this.http.post(`/v1/subscriptions/${segment(id)}/pause`, params, options);
  }
  resume(id: string, options?: RequestOptions): Promise<T.Subscription> {
    return this.http.post(`/v1/subscriptions/${segment(id)}/resume`, {}, options);
  }
}

/** Narrows a list of invoices. */
export interface InvoiceFilter {
  /** invoice, unless you say quote. */
  kind?: "invoice" | "quote";
  status?: "all" | "draft" | "unpaid" | "overdue" | "paid" | "cancelled";
  /** Part of the customer's name or email, or of the number. */
  search?: string;
}

/** Invoices and quotes; kind tells them apart. */
export class Invoices extends Resource {
  /** Starts a draft. Nobody sees it until you send it. */
  create(params: T.InvoiceCreateParams, options?: RequestOptions): Promise<T.Invoice> {
    return this.http.post("/v1/invoices", params, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.Invoice> {
    return this.http.get(`/v1/invoices/${segment(id)}`, {}, options);
  }
  /** One page, newest first. */
  list(params: ListParams & InvoiceFilter = {}, options?: RequestOptions): Promise<T.InvoiceList> {
    return this.http.get("/v1/invoices", params, options);
  }
  listAll(params: PageSize & InvoiceFilter = {}, options?: RequestOptions): AsyncGenerator<T.Invoice, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (each) => each.id);
  }
  /** Changes only what you pass. Once sent, only due_on and remind. */
  update(id: string, params: T.InvoiceUpdateParams, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "", params, options);
  }
  /** Numbers a draft and emails it, or with email false leaves its url to you. */
  send(id: string, params: T.InvoiceSendParams = {}, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "/send", params, options);
  }
  /** Nobody can pay or accept it any more. */
  cancel(id: string, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "/cancel", {}, options);
  }
  /** Deletes a draft for good. */
  discard(id: string, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "/discard", {}, options);
  }
  /** Emails the customer again, at most once in 24 hours. */
  remind(id: string, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "/remind", {}, options);
  }
  /** Counts money you were paid directly. */
  recordPayment(id: string, params: T.InvoicePaymentParams, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, "/payments", params, options);
  }
  /** Takes back a payment recorded by mistake. */
  removePayment(id: string, paymentId: string, options?: RequestOptions): Promise<T.Invoice> {
    return this.act(id, `/payments/${segment(paymentId)}/remove`, {}, options);
  }
  private act(id: string, action: string, params: object, options?: RequestOptions): Promise<T.Invoice> {
    return this.http.post(`/v1/invoices/${segment(id)}${action}`, params, options);
  }
}

export class Refunds extends Resource {
  /** Refunds an order. Leave amount out to refund everything that is left. */
  create(orderId: string, params: T.RefundCreateParams = {}, options?: RequestOptions): Promise<T.Refund> {
    return this.http.post(`/v1/orders/${segment(orderId)}/refunds`, params, options);
  }
  /** Every refund of one order. */
  list(orderId: string, options?: RequestOptions): Promise<T.RefundList> {
    return this.http.get(`/v1/orders/${segment(orderId)}/refunds`, {}, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.Refund> {
    return this.http.get(`/v1/refunds/${segment(id)}`, {}, options);
  }
}

export class Balance extends Resource {
  retrieve(params: { currency?: string } = {}, options?: RequestOptions): Promise<T.Balance> {
    return this.http.get("/v1/balance", params, options);
  }
}

export class Holds extends Resource {
  list(params: { status?: T.Hold["status"]; currency?: string } = {}, options?: RequestOptions): Promise<T.HoldList> {
    return this.http.get("/v1/holds", params, options);
  }
}

export class Payouts extends Resource {
  list(params: ListParams = {}, options?: RequestOptions): Promise<T.PayoutList> {
    return this.http.get("/v1/payouts", params, options);
  }
  listAll(params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.Payout, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (payout) => payout.id);
  }
  /** One payout with a summary of what it is made of. */
  retrieve(id: string, options?: RequestOptions): Promise<T.Payout> {
    return this.http.get(`/v1/payouts/${segment(id)}`, {}, options);
  }
  /** The payments, refunds and disputes behind a payout, oldest first. limit goes up to 1000. */
  listTransactions(id: string, params: ListParams = {}, options?: RequestOptions): Promise<T.PayoutTransactionList> {
    return this.http.get(`/v1/payouts/${segment(id)}/transactions`, params, options);
  }
  /** Every one of them, fetching pages as you go. Their net adds up to the payout. */
  listAllTransactions(id: string, params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.PayoutTransaction, void, undefined> {
    return pages((starting_after) => this.listTransactions(id, { limit: 1000, ...params, starting_after }, options), (line) => line.id);
  }
}

export class Disputes extends Resource {
  list(params: ListParams = {}, options?: RequestOptions): Promise<T.DisputeList> {
    return this.http.get("/v1/disputes", params, options);
  }
  listAll(params: PageSize = {}, options?: RequestOptions): AsyncGenerator<T.Dispute, void, undefined> {
    return pages((starting_after) => this.list({ limit: 100, ...params, starting_after }, options), (dispute) => dispute.id);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.Dispute> {
    return this.http.get(`/v1/disputes/${segment(id)}`, {}, options);
  }
  /** Saves evidence, and sends it when submit is true. */
  update(id: string, params: T.DisputeUpdateParams, options?: RequestOptions): Promise<T.Dispute> {
    return this.http.post(`/v1/disputes/${segment(id)}`, params, options);
  }
  /** Concedes the dispute. This cannot be undone. */
  close(id: string, params: T.DisputeCloseParams = {}, options?: RequestOptions): Promise<T.Dispute> {
    return this.http.post(`/v1/disputes/${segment(id)}/close`, params, options);
  }
}

export class Account extends Resource {
  retrieve(options?: RequestOptions): Promise<T.Account> {
    return this.http.get("/v1/account", {}, options);
  }
  createOnboardingLink(params: T.OnboardingLinkParams = {}, options?: RequestOptions): Promise<T.AccountLink> {
    return this.http.post("/v1/account/onboarding_link", params, options);
  }
}

export class WebhookEndpoints extends Resource {
  /** Store the secret in the answer: no other call returns it. */
  create(params: T.WebhookEndpointCreateParams, options?: RequestOptions): Promise<T.WebhookEndpoint & { secret: string }> {
    return this.http.post("/v1/webhook_endpoints", params, options);
  }
  list(options?: RequestOptions): Promise<T.WebhookEndpointList> {
    return this.http.get("/v1/webhook_endpoints", {}, options);
  }
  retrieve(id: string, options?: RequestOptions): Promise<T.WebhookEndpoint> {
    return this.http.get(`/v1/webhook_endpoints/${segment(id)}`, {}, options);
  }
  disable(id: string, options?: RequestOptions): Promise<T.WebhookEndpoint> {
    return this.http.post(`/v1/webhook_endpoints/${segment(id)}/disable`, {}, options);
  }
  listDeliveries(id: string, params: DeliveryListParams = {}, options?: RequestOptions): Promise<T.WebhookDeliveryList> {
    return this.http.get(`/v1/webhook_endpoints/${segment(id)}/deliveries`, params, options);
  }
  listAllDeliveries(id: string, params: Omit<DeliveryListParams, "starting_after"> = {}, options?: RequestOptions): AsyncGenerator<T.WebhookDelivery, void, undefined> {
    return pages(
      (starting_after) => this.listDeliveries(id, { limit: 100, ...params, starting_after }, options),
      (delivery) => delivery.event,
    );
  }
  /** One delivery with the body that was sent and what your server answered each time. */
  retrieveDelivery(id: string, eventId: string, options?: RequestOptions): Promise<T.WebhookDeliveryDetail> {
    return this.http.get(`/v1/webhook_endpoints/${segment(id)}/deliveries/${segment(eventId)}`, {}, options);
  }
  /** Queues one more delivery of an event. */
  resend(id: string, params: T.WebhookResendParams, options?: RequestOptions): Promise<T.WebhookDelivery> {
    return this.http.post(`/v1/webhook_endpoints/${segment(id)}/resend`, params, options);
  }
  /** Queues everything that ran out of attempts, up to 1,000 at a time. */
  resendFailed(id: string, options?: RequestOptions): Promise<T.WebhookResendSummary> {
    return this.http.post(`/v1/webhook_endpoints/${segment(id)}/resend_failed`, {}, options);
  }
  /** Sends an invented event, signed like a real one. order.completed unless you name another. */
  sendTest(id: string, params: T.WebhookTestParams = {}, options?: RequestOptions): Promise<T.WebhookDelivery> {
    return this.http.post(`/v1/webhook_endpoints/${segment(id)}/test`, params, options);
  }
}

export default JWallet;
