import type { Metadata } from "next";
import { Code } from "@/components/docs/Code";
import { A, DocTitle, H2, Ic, Next, Note, P, Step, Steps, Table } from "@/components/docs/prose";

export const metadata: Metadata = { title: "On your website", description: "A buy button and a checkout that opens over your own page, from one snippet." };

const BUTTON = `<script async src="https://jwallet.example/embed/v1.js"></script>
<jwallet-button link="CODE">
  <a href="https://jwallet.example/pay/CODE">Buy for $24.00</a>
</jwallet-button>`;

const LOOKS = `<!-- The site's own colours, on every button -->
<style>
  jwallet-button {
    --jwallet-button-background: #22392b;
    --jwallet-button-color: #f5efe2;
    --jwallet-button-radius: 4px;
  }
</style>`;

const EVENTS = `document.addEventListener("jwallet:paid", (event) => {
  const { order, amount, currency, link } = event.detail;
  document.querySelector("#thanks").hidden = false;
});`;

const OPEN = `// Your server made the order with POST /v1/orders and sent its id to the page.
const checkout = JWallet.open({
  order: orderId,
  onPaid: (payment) => console.log("paid", payment.order),
  onClose: (payment) => {
    if (payment) location.assign("/thanks?order=" + payment.order);
  },
});`;

const POLICY = `script-src  https://jwallet.example
frame-src   https://jwallet.example
connect-src https://jwallet.example`;

export default function WebsiteGuide() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="On your website">
        Paste a button into a page you already have. The checkout opens over that page, and the buyer never leaves it.
      </DocTitle>

      <H2>A button from the dashboard</H2>
      <Steps>
        <Step title="Have something to sell">
          <P>
            A button sells one <A href="/docs/payment-links">payment link</A>. The price and the number left live with the link, on our side,
            so nobody can change them by editing the page.
          </P>
        </Step>
        <Step title="Copy the snippet">
          <P>
            Open <A href="/dashboard/website">Website</A>, pick the link, choose how the button looks and press it to try it. Then copy the
            lines and paste them where the button should be.
          </P>
        </Step>
        <Step title="Buy from yourself">
          <P>
            With a test business real cards are refused, so use the <A href="/docs/testing">test cards</A> on your live page as much as you
            like.
          </P>
        </Step>
      </Steps>

      <H2>What you paste</H2>
      <Code title="HTML" language="html">
        {BUTTON}
      </Code>
      <P>
        The first line is needed once a page, however many buttons it has. The link inside the tag gives the button its words, and is what
        people get if scripts are off or blocked. The button turns itself off when the last one is sold or the link is switched off.
      </P>
      <Table
        head={["Attribute", "What it does"]}
        rows={[
          [<Ic key="a">link</Ic>, "The code at the end of the payment link's address. Required."],
          [<Ic key="a">look</Ic>, "dark, light or outline."],
          [<Ic key="a">shape</Ic>, "pill, rounded or square."],
          [<Ic key="a">layout</Ic>, "card adds the name, the description and the price above the button."],
          [<Ic key="a">success-url</Ic>, "Where to go once the buyer has paid and closed the checkout. The order's id is added as order_id."],
        ]}
      />
      <Code title="Your own colours" language="html">
        {LOOKS}
      </Code>

      <H2>How people pay</H2>
      <P>
        By card, in the window over your page, without an account. Someone with a jwallet balance presses the second button: a jwallet window
        opens where they sign in and pay, and your page moves on by itself when they have. Signing in never happens inside another site&apos;s
        page.
      </P>
      <P>
        Some page builders, Wix among them, keep pasted code in a small frame of its own. A window over the page would be cut off there, so
        the checkout opens in a new tab instead.
      </P>

      <H2>Knowing it was paid</H2>
      <Code title="In the page" language="typescript">
        {EVENTS}
      </Code>
      <Note>
        Use this to say thank you, never to ship. Anything in a browser can be made up. Ship when your server gets{" "}
        <Ic>order.completed</Ic>, a <A href="/docs/webhooks">webhook</A> that is signed and tried again until it arrives.
      </Note>

      <H2>A checkout for your own cart</H2>
      <P>
        If your site works out what the buyer owes, make an order on your server and open the checkout for it. The amount is the order&apos;s,
        so the page cannot change it.
      </P>
      <Code title="In the page" language="typescript">
        {OPEN}
      </Code>
      <P>
        <Ic>JWallet</Ic> exists once the script has loaded; a <Ic>jwallet:ready</Ic> event on the document says when. It also takes{" "}
        <Ic>link</Ic> instead of <Ic>order</Ic>.
      </P>

      <H2>If your site has a Content-Security-Policy</H2>
      <P>Add our address to three lists. No inline script or style is needed.</P>
      <Code title="Content-Security-Policy" language="text">
        {POLICY}
      </Code>

      <Next
        links={[
          { href: "/docs/testing", title: "Test cards", text: "Pay, get declined, be asked by the bank." },
          { href: "/docs/webhooks", title: "Webhooks", text: "Hear about each sale on your server." },
        ]}
      />
    </div>
  );
}
