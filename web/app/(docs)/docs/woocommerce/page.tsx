import type { Metadata } from "next";
import { Code } from "@/components/docs/Code";
import { A, DocTitle, H2, Ic, Next, Note, P, Step, Steps, Table } from "@/components/docs/prose";

export const metadata: Metadata = { title: "WooCommerce", description: "Take cards and jwallet balances at a WooCommerce checkout, with refunds and disputes kept in step." };

const CONFIG = `define( 'JWALLET_API_URL', 'http://localhost:3001' );`;

export default function WooCommerceGuide() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="WooCommerce">
        A plugin that adds jwallet to a WooCommerce checkout. Nothing to write: one key connects it.
      </DocTitle>

      <H2>Set it up</H2>
      <Steps>
        <Step title="Install the plugin">
          <P>
            Download it from <A href="/dashboard/website">Website</A> in the dashboard. In WordPress open Plugins, Add New, Upload Plugin, choose
            the file and activate it. It needs WordPress 6.4, WooCommerce 8.2 and PHP 7.4, or newer.
          </P>
        </Step>
        <Step title="Paste a test key">
          <P>
            Make one under <A href="/dashboard/api-keys">API keys</A>, then open WooCommerce, Settings, Payments, jwallet. Paste it, turn jwallet
            on and save. The plugin checks the key and creates its own <A href="/docs/webhooks">webhook endpoint</A>.
          </P>
        </Step>
        <Step title="Buy from yourself">
          <P>
            In test mode only signed-in shop staff see jwallet at the checkout, so this is safe in a shop that is open. Pay with card{" "}
            <Ic>4242 4242 4242 4242</Ic> or another <A href="/docs/testing">test card</A>. The order says it was a test.
          </P>
        </Step>
        <Step title="Go live">
          <P>Paste your live key and switch the mode to Live. Orders made in test mode are still refunded in test mode.</P>
        </Step>
      </Steps>

      <H2>What happens to an order</H2>
      <Table
        head={["In jwallet", "In WooCommerce"]}
        rows={[
          ["Paid in full", "Processing, or Completed when there is nothing to ship"],
          ["Paid with one of your jwallet discount codes", "The same, with the code as a line on the order and the total lowered"],
          ["Paid, but not the order's total", "On hold, with a note. The order changed while it was being paid"],
          ["Refunded from either side", "The refund is on the order, once"],
          ["A refund did not go through", "On hold, with a note"],
          ["Disputed", "On hold, with the date to answer by"],
          ["Dispute won", "Back to where it was"],
          ["Dispute lost", "Refunded, with the reason Lost dispute"],
        ]}
      />
      <P>
        The plugin never marks an order paid on the word of a browser or of a message alone. It asks jwallet for the order and compares the amount
        and the currency first.
      </P>

      <H2>The checkout</H2>
      <P>
        By default it opens over your shop, as on <A href="/docs/website">any website</A>. You can send buyers to our page instead, where
        signed-in customers can also use their rewards. Both the classic checkout and the one made of blocks work.
      </P>
      <P>
        WooCommerce works out the tax and stays the place to report it for these orders. If you have also set a tax rate in jwallet, our checkout
        and reports show that rate inside the amount; the price does not change.
      </P>
      <Note>Prices must be in US dollars. In any other currency jwallet does not appear at the checkout.</Note>

      <H2>When something looks wrong</H2>
      <Table
        head={["You see", "Do this"]}
        rows={[
          ["No message from jwallet yet", "Send a test event from Webhooks in the dashboard. If it does not arrive, a firewall or a maintenance page is in the way"],
          ["jwallet cannot reach this site", "Your shop needs a public https address. Until then an order is marked paid when the buyer returns to the shop"],
          ["We do not know if the money went back", "Press Refund again with the same amount. It is never sent twice"],
          ["jwallet is missing at the checkout", "Check that it is on, that the currency is US dollars, and in test mode that you are signed in as staff"],
        ]}
      />
      <P>Details are under WooCommerce, Status, Logs, in the log named jwallet. To point the plugin at another address, set it in wp-config.php:</P>
      <Code title="wp-config.php" language="text">
        {CONFIG}
      </Code>

      <Next
        links={[
          { href: "/docs/testing", title: "Test cards", text: "Pay, get declined, be asked by the bank." },
          { href: "/docs/webhooks", title: "Webhooks", text: "How your own software hears about payments." },
        ]}
      />
    </div>
  );
}
