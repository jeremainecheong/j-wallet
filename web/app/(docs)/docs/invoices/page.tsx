import type { Metadata } from "next";
import { Samples } from "@/components/docs/Code";
import { DocTitle, H2, Ic, Next, Note, P, Step, Steps, Table } from "@/components/docs/prose";
import { samplesFor } from "@/lib/docs/samples";
import { operationById } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Invoices and quotes", description: "Bill a customer by name, be paid online, and let the reminders send themselves." };

export default function InvoicesGuide() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Invoices and quotes">
        Bill a customer by name. They open the invoice from an email or a link, pay online, and you see what is still owed.
      </DocTitle>

      <H2>From the dashboard</H2>
      <Steps>
        <Step title="Write it">
          <P>Open Invoices and choose New invoice. Add the customer and the lines, with tax if you charge it. The name of something you sell at the till brings its price and tax with it. It saves itself as a draft while you type.</P>
        </Step>
        <Step title="Send it">
          <P>
            We email it, or you share the link yourself. It gets the next number in your series, and what it says is final from then on.
            You can still move the due date.
          </P>
        </Step>
        <Step title="Be paid">
          <P>The invoice&apos;s page shows each payment and what is left. If a customer pays by bank transfer or cash, record it there.</P>
        </Step>
      </Steps>

      <H2>From your server</H2>
      <P>
        Create a draft, then send it. The <Ic>url</Ic> is the customer&apos;s page, with a PDF to keep.
      </P>
      <Samples samples={samplesFor(operationById("createInvoice"))} label="Create an invoice in" />
      <Samples samples={samplesFor(operationById("sendInvoice"))} label="Send an invoice in" />
      <Table
        head={["To", "Send"]}
        rows={[
          ["Ask for a deposit first", <Ic key="v">deposit=10000</Ic>],
          ["Let them pay in parts", <Ic key="v">part_payments=true</Ic>],
          ["Stop the reminders", <Ic key="v">remind=false</Ic>],
          ["Make a quote", <Ic key="v">kind=quote</Ic>],
          ["Email nobody and share the link yourself", <Ic key="v">email=false</Ic>],
        ]}
      />

      <H2>Reminders</H2>
      <P>
        We email the customer three days before an invoice is due, on the day, and 3, 7 and 14 days after, at nine in the morning where
        you are. Reminders stop when it is paid or cancelled, and wait while a payment is refunded or disputed.
      </P>

      <H2>Quotes</H2>
      <P>
        A quote is open until its date. When the customer accepts it, it turns into an invoice for the same amount, already sent and due
        after the days you chose. The quote&apos;s <Ic>invoice</Ic> says which one.
      </P>

      <H2>Knowing what was paid</H2>
      <P>
        Each payment online makes an ordinary order, so refunds and payouts work as they do for any other sale. The order&apos;s{" "}
        <Ic>invoice</Ic> says what it paid towards. Listen for <Ic>invoice.paid</Ic> to know when nothing is left to pay.
      </P>
      <Note>A refund gives the money back but does not make the invoice unpaid again. To bill the amount once more, send a new invoice.</Note>

      <Next
        links={[
          { href: "/docs/api/invoices", title: "Invoices", text: "Every field and call." },
          { href: "/docs/webhooks", title: "Webhooks", text: "Hear about each payment the moment it arrives." },
        ]}
      />
    </div>
  );
}
