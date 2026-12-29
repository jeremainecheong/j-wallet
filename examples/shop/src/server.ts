// Starts the shop: checks the account can take payments, registers the webhook
// endpoint the first time, then listens.
import { JWallet } from "jwallet";
import { createShop } from "./shop.ts";
import { Store } from "./store.ts";

const port = Number(process.env.PORT ?? 4242);
const host = process.env.HOST ?? "127.0.0.1";
const baseUrl = process.env.SHOP_URL ?? `http://localhost:${port}`;
// Where J-Wallet's servers reach this shop. Not always the same as the
// browser's address, for example when J-Wallet runs in Docker.
const webhookUrl = process.env.WEBHOOK_URL ?? `${baseUrl}/webhooks`;

const jwallet = new JWallet(); // reads JWALLET_API_KEY and JWALLET_BASE_URL
const store = new Store(process.env.SHOP_DB ?? "shop.db");

const account = await jwallet.account.retrieve();
if (!account.charges_enabled) {
  const link = await jwallet.account.createOnboardingLink({
    legal_name: "Plate & Press",
    support_email: "hello@plateandpress.example",
    return_url: baseUrl,
  });
  console.log(`This account cannot take payments yet. Finish verification first:\n  ${link.url}`);
}

// The secret is in the answer to create and nowhere else, so keep it. A real
// shop would create the endpoint once by hand and put the secret in its vault.
if (!process.env.JWALLET_WEBHOOK_SECRET && store.setting("webhook_url") !== webhookUrl) {
  const endpoint = await jwallet.webhookEndpoints.create({
    url: webhookUrl,
    enabled_events: ["order.completed", "refund.succeeded", "refund.failed"],
  });
  store.saveSetting("webhook_secret", endpoint.secret!);
  store.saveSetting("webhook_url", webhookUrl);
  console.log(`Registered ${webhookUrl} for webhooks`);
}

createShop({
  jwallet,
  store,
  baseUrl,
  webhookSecret: () => process.env.JWALLET_WEBHOOK_SECRET ?? store.setting("webhook_secret"),
}).listen(port, host, () => console.log(`Plate & Press is open at ${baseUrl}`));
