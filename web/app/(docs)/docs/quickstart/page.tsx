import type { Metadata } from "next";
import { Code, Samples } from "@/components/docs/Code";
import { A, DocTitle, H2, Ic, Next, Note, P, Step, Steps } from "@/components/docs/prose";
import { FIRST_ORDER, HANDLER, INSTALL } from "@/lib/docs/guides";
import { samplesFor } from "@/lib/docs/samples";
import { operationById } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Quickstart", description: "Take your first jwallet payment, step by step." };

export default function Quickstart() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Quickstart">Take a payment, hear about it and refund it. All of it runs on your machine with test money.</DocTitle>
      <Steps>
        <Step title="Start jwallet and get a key">
          <P>You need Docker and the jwallet repository. The first start builds everything and takes a few minutes.</P>
          <Code title="Terminal">{`make stack

# Creates a shop that can take payments, and prints its secret key once
docker compose -f deploy/compose/docker-compose.yml -f deploy/compose/docker-compose.apps.yml \\
  exec edge-api bin/rails jwallet:merchant NAME="My shop"`}</Code>
          <P>
            The key starts with <Ic>sk_test_</Ic>. Anyone who has it can act as your shop, so keep it on your server and out of your
            repository.
          </P>
          <Samples samples={INSTALL} label="Set up" />
        </Step>

        <Step title="Create an order">
          <P>
            Amounts are whole numbers in the smallest unit of the currency, so 4200 is $42.00. Set them on your server, never from
            something the browser sent.
          </P>
          <Samples samples={FIRST_ORDER} label="Create an order in" />
        </Step>

        <Step title="Send the buyer to checkout">
          <P>
            Redirect the buyer to the order&apos;s <Ic>checkout_url</Ic>. Open it yourself to try: continue as a sandbox guest, pay
            with the card 4242 4242 4242 4242, any future date and any code. Afterwards checkout offers the way back to your <Ic>return_url</Ic>, with <Ic>order_id</Ic> added to it.
          </P>
          <Note>Coming back is not proof of payment. Anyone can open your return page. Wait for the webhook before you ship.</Note>
        </Step>

        <Step title="Hear that it was paid">
          <P>
            Register an address on your server. The answer holds a <Ic>secret</Ic> that is shown only once: store it next to your API key.
            If jwallet runs in Docker, it reaches your machine at <Ic>http://host.docker.internal:4242</Ic>.
          </P>
          <Samples samples={samplesFor(operationById("createWebhookEndpoint"))} label="Create an endpoint in" />
          <P>
            Then receive the events there. Check the signature, do the work once per event, and answer with 200. The{" "}
            <A href="/docs/webhooks">webhook guide</A> explains each part.
          </P>
          <Samples samples={HANDLER} label="Receive webhooks in" />
        </Step>

        <Step title="Give the money back">
          <P>
            Leave <Ic>amount</Ic> out to refund everything. The refund starts as pending, and <Ic>refund.succeeded</Ic> tells you when the
            buyer has the money.
          </P>
          <Samples samples={samplesFor(operationById("createRefund"))} label="Refund in" />
        </Step>
      </Steps>

      <H2>See it all working</H2>
      <P>
        The repository has a small print shop that does everything on this page in a few hundred lines of TypeScript. Look in{" "}
        <Ic>examples/shop</Ic>; <Ic>src/shop.ts</Ic> holds every line that talks to jwallet.
      </P>
      <Code title="Terminal">{`(cd sdks/typescript && npm ci)
cd examples/shop && npm install
JWALLET_API_KEY=sk_test_your_key HOST=0.0.0.0 \\
  WEBHOOK_URL=http://host.docker.internal:4242/webhooks npm start`}</Code>

      <Next
        links={[
          { href: "/docs/webhooks", title: "Webhooks", text: "Signatures, repeats and what happens when your server is down." },
          { href: "/docs/testing", title: "Test cards", text: "Declines, disputes and bank checks on demand." },
        ]}
      />
    </div>
  );
}
