// The integration: everything here that talks to J-Wallet.
//
//   1. POST /buy       creates an order and sends the buyer to its checkout page
//   2. POST /webhooks  hears that the order was paid, and marks the sale paid
//   3. GET  /thanks    where checkout sends the buyer back to
//   4. POST /refund    gives the money back
import { randomUUID } from "node:crypto";
import { createServer, type IncomingMessage, type Server, type ServerResponse } from "node:http";
import { APIError, constructEvent, JWalletError, SignatureVerificationError, type JWallet } from "jwallet";
import { errorPage, homePage, products, salesPage, thanksPage } from "./pages.ts";
import type { Store } from "./store.ts";

export interface ShopOptions {
  jwallet: JWallet;
  store: Store;
  webhookSecret: () => string | undefined;
  /** This shop's own address, as the buyer's browser sees it. */
  baseUrl: string;
}

export function createShop({ jwallet, store, webhookSecret, baseUrl }: ShopOptions): Server {
  async function buy(req: IncomingMessage, res: ServerResponse) {
    const wanted = form(await read(req)).get("product");
    const product = products.find((p) => p.id === wanted);
    if (!product) return html(res, 404, errorPage("We do not sell that."));

    // The shop writes down its own sale first. Its id is the idempotency key:
    // if this request is repeated for the same sale, it finds the same order.
    const sale = randomUUID();
    store.addSale(sale, product.id, product.price);
    const order = await jwallet.orders.create(
      {
        amount: product.price, // set by the shop's catalogue, never by the form
        currency: "usd",
        merchant_reference: sale,
        return_url: `${baseUrl}/thanks?sale=${sale}`,
      },
      { idempotencyKey: sale },
    );
    store.linkOrder(sale, order.id);
    redirect(res, order.checkout_url);
  }

  async function webhook(req: IncomingMessage, res: ServerResponse) {
    const secret = webhookSecret();
    if (!secret) return void res.writeHead(503).end();

    let event;
    try {
      // The raw bytes, exactly as they arrived: parsing first breaks the signature.
      event = constructEvent(await read(req), req.headers["jwallet-signature"], secret);
    } catch (error) {
      if (!(error instanceof SignatureVerificationError)) throw error;
      return void res.writeHead(400).end(error.message);
    }

    store.once(event.id, () => {
      switch (event.type) {
        case "order.completed":
          // Paid in full. A real shop would send the parcel here.
          store.setStatus(event.data.order.merchant_reference, "waiting", "paid");
          break;
        case "refund.succeeded": {
          const sale = store.saleForOrder(event.data.order_id);
          if (sale) store.setStatus(sale.id, "refunding", "refunded");
          break;
        }
        case "refund.failed": {
          const sale = store.saleForOrder(event.data.order_id);
          if (sale) store.setStatus(sale.id, "refunding", "paid");
          break;
        }
      }
    });
    // Any 2xx says "got it", also for a repeat or an event this shop ignores.
    res.writeHead(200).end();
  }

  async function refund(req: IncomingMessage, res: ServerResponse) {
    const sale = store.sale(form(await read(req)).get("sale") ?? "");
    if (!sale?.jwallet_order || !store.setStatus(sale.id, "paid", "refunding")) return redirect(res, "/sales");
    try {
      await jwallet.refunds.create(sale.jwallet_order, { reason: "requested_by_customer" }, { idempotencyKey: `refund-${sale.id}` });
    } catch (error) {
      // A refusal is final, so the sale goes back to paid. With no answer it
      // stays "refunding": the webhook says how it ended.
      if (error instanceof APIError) store.setStatus(sale.id, "refunding", "paid");
      throw error;
    }
    redirect(res, "/sales");
  }

  async function route(req: IncomingMessage, res: ServerResponse) {
    const url = new URL(req.url ?? "/", baseUrl);
    switch (`${req.method} ${url.pathname}`) {
      case "GET /":
        return html(res, 200, homePage());
      case "POST /buy":
        return buy(req, res);
      case "POST /webhooks":
        return webhook(req, res);
      case "GET /thanks": {
        // Anyone can type this address, so it proves nothing. It only shows
        // what the webhook has already recorded.
        const sale = store.sale(url.searchParams.get("sale") ?? "");
        return sale ? html(res, 200, thanksPage(sale)) : html(res, 404, errorPage("We do not know that order."));
      }
      case "GET /sales":
        return html(res, 200, salesPage(store.sales()));
      case "POST /refund":
        return refund(req, res);
      default:
        return html(res, 404, errorPage("There is nothing here."));
    }
  }

  return createServer((req, res) => {
    route(req, res).catch((error: unknown) => {
      // The request id is what to quote when you ask J-Wallet for help.
      const details = error instanceof APIError ? `${error.code} (request ${error.requestId})` : "";
      console.error(details, error);
      if (res.headersSent) return void res.end();
      const text = error instanceof JWalletError ? "The payment could not be started. You were not charged." : "Something went wrong.";
      html(res, 502, errorPage(text));
    });
  });
}

async function read(req: IncomingMessage, limit = 1_000_000): Promise<Buffer> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req as AsyncIterable<Buffer>) {
    size += chunk.length;
    if (size > limit) throw new Error("request body is too large");
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

const form = (body: Buffer) => new URLSearchParams(body.toString());

function html(res: ServerResponse, status: number, body: string) {
  res.writeHead(status, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" }).end(body);
}

function redirect(res: ServerResponse, to: string) {
  res.writeHead(303, { location: to }).end();
}
