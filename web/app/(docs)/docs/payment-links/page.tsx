import type { Metadata } from "next";
import { Samples } from "@/components/docs/Code";
import { DocTitle, H2, Ic, Next, Note, P, Step, Steps, Table } from "@/components/docs/prose";
import { samplesFor } from "@/lib/docs/samples";
import { operationById } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Payment links", description: "Sell from a link or a printed QR code, with no shop of your own." };

export default function PaymentLinksGuide() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Payment links">
        Sell something without building a checkout. Make a link, share it or print its QR code, and every payment arrives as an order.
      </DocTitle>

      <H2>From the dashboard</H2>
      <Steps>
        <Step title="Create the link">
          <P>
            Open Payment links, choose New link and say what you are selling. Set a price, or let the buyer choose the amount, which suits
            tips and donations.
          </P>
        </Step>
        <Step title="Share it">
          <P>
            Copy the address into a message or a profile, save the QR code as an image, or print the poster for a counter or a stall. The
            code never changes, so a printed one keeps working when you edit the text.
          </P>
        </Step>
        <Step title="Watch it sell">
          <P>The link&apos;s page shows what it has collected, how many are left and each order. Stop and restart sales with one switch.</P>
        </Step>
      </Steps>

      <H2>What the buyer does</H2>
      <P>
        They open the link and pay by card, with no account and no sign-in. An email address is optional and only used to send a receipt.
        Buyers with a jwallet account can sign in and pay from their balance, a saved card or both.
      </P>

      <H2>From your server</H2>
      <P>
        Everything above is in the API too. Share the <Ic>url</Ic> you get back.
      </P>
      <Samples samples={samplesFor(operationById("createPaymentLink"))} label="Create a payment link in" />
      <Table
        head={["To sell", "Send"]}
        rows={[
          ["At one price", <Ic key="v">amount=6500</Ic>],
          ["At a price the buyer chooses", <Ic key="v">pricing=open</Ic>],
          ["Only so many", <Ic key="v">quantity=12</Ic>],
          ["And bring the buyer back to you", <Ic key="v">return_url=https://your.shop/thanks</Ic>],
        ]}
      />
      <P>
        The price cannot change once a link exists, because people may be looking at it. Make a new link instead and set{" "}
        <Ic>active=false</Ic> on the old one.
      </P>

      <H2>Knowing what was sold</H2>
      <P>
        Each payment makes an ordinary order, so the <Ic>order.completed</Ic> webhook, refunds and payouts work as they do for any other
        sale. The order&apos;s <Ic>payment_link</Ic> says where it came from, and <Ic>GET /v1/orders?payment_link=</Ic> lists the orders
        of one link.
      </P>
      <Note>
        A limited item is held for a buyer from the moment they pay, so two people cannot buy the last one. It goes back on sale if the
        payment fails. A refund does not put it back: raise <Ic>quantity</Ic> to sell it again.
      </Note>

      <Next
        links={[
          { href: "/docs/website", title: "On your website", text: "The same link as a button on a page of yours." },
          { href: "/docs/api/payment-links", title: "Payment links", text: "Every field and call." },
          { href: "/docs/webhooks", title: "Webhooks", text: "Hear about each sale the moment it is paid." },
        ]}
      />
    </div>
  );
}
