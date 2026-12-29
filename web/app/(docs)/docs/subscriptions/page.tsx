import type { Metadata } from "next";
import { Samples } from "@/components/docs/Code";
import { DocTitle, H2, Ic, Next, Note, P, Step, Steps, Table } from "@/components/docs/prose";
import { samplesFor } from "@/lib/docs/samples";
import { operationById } from "@/lib/docs/spec";

export const metadata: Metadata = {
  title: "Subscriptions",
  description: "Sell a membership or a monthly pass that renews by itself.",
};

export default function SubscriptionsGuide() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Subscriptions">
        Sell something that renews by itself, such as a monthly coffee pass. Customers join on a page of ours, and every payment arrives as
        an order.
      </DocTitle>

      <H2>From the dashboard</H2>
      <Steps>
        <Step title="Create a plan">
          <P>Open Subscriptions, choose New plan, and set a name, a price and how often it renews. Add free days if you like.</P>
        </Step>
        <Step title="Share its page">
          <P>Copy the address into a message, put it on your site, or print its QR code for the counter.</P>
        </Step>
        <Step title="Watch it grow">
          <P>The page shows what comes in each month, who joined, who left, and which payments need a hand.</P>
        </Step>
      </Steps>

      <H2>What the customer does</H2>
      <P>
        They sign in, see the price and the date of every next payment, and pay from their balance or a card. They can pause, change what
        pays or leave from their wallet at any time, without asking you. Whatever they paid for runs to its end.
      </P>

      <H2>From your server</H2>
      <P>
        Make a plan and send people to its <Ic>url</Ic>.
      </P>
      <Samples samples={samplesFor(operationById("createSubscriptionPlan"))} label="Create a plan in" />
      <P>
        The price cannot change, because people agreed to it. To raise it, make a new plan and set <Ic>status=closed</Ic> on the old one.
        Everyone on the old plan stays at their price.
      </P>

      <H2>Switching between plans</H2>
      <P>
        Set <Ic>switchable=true</Ic> on a plan and members of your other plans can move to it from their wallet. They choose today, and
        pay the new price less what they have not used, or the day their paid time is over. You are told with{" "}
        <Ic>subscription.updated</Ic>: <Ic>plan</Ic> is what they have now and <Ic>next_plan</Ic> what begins at the end of the period.
        The difference taken off is <Ic>credit</Ic> on the payment, and never money you owe.
      </P>

      <H2>Something to use at the counter</H2>
      <P>
        A plan can include something, such as one coffee a day or eight classes a month. The customer presses Use on their phone, and your
        till shows it at the same moment with the same four digits. What is not used is not saved up, and a day begins at midnight in your
        time zone.
      </P>
      <P>
        If you have a till of your own, or a customer comes without their phone, use one for them. It answers <Ic>409</Ic> when none is
        left.
      </P>
      <Samples samples={samplesFor(operationById("useSubscription"))} label="Use one in" />

      <H2>Giving people what they pay for</H2>
      <P>Listen to these events, and open or close the door when they arrive.</P>
      <Table
        head={["Event", "What to do"]}
        rows={[
          [<Ic key="e">subscription.created</Ic>, "Someone joined, or began their free days. Let them in"],
          [<Ic key="e">subscription.renewed</Ic>, "The next period is paid. Keep them in"],
          [<Ic key="e">subscription.payment_failed</Ic>, "Nothing yet. We try again and tell the customer"],
          [<Ic key="e">subscription.updated</Ic>, "They switched, paused or chose to leave. Look at the plan and the dates"],
          [<Ic key="e">subscription.canceled</Ic>, "It is over. Let them out"],
        ]}
      />

      <H2>When a payment fails</H2>
      <P>
        We try again after 1, 3, 5 and 7 days, or after 1, 3 and 5 days on a weekly plan. The customer hears about it each time and can
        pay at once. If nothing works the subscription ends, and nobody owes anything. A card that was reported lost or has expired is not
        tried again until the customer chooses another.
      </P>
      <Note>
        A refund goes through the order of that payment, as for any other sale, and does not end the subscription. A disputed payment does
        end it.
      </Note>

      <Next
        links={[
          { href: "/docs/api/subscriptions", title: "Subscriptions", text: "Every field and call." },
          { href: "/docs/webhooks", title: "Webhooks", text: "Check that an event really came from us." },
        ]}
      />
    </div>
  );
}
