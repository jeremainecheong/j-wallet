import type { Metadata } from "next";
import { Code, Samples } from "@/components/docs/Code";
import { A, DocTitle, H2, Ic, List, Next, Note, P, Table } from "@/components/docs/prose";
import { HANDLER, TEST_HEADER } from "@/lib/docs/guides";
import { samplesFor } from "@/lib/docs/samples";
import { events, operationById } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Webhooks", description: "Receive, check and handle the events jwallet sends you." };

export default function Webhooks() {
  const completed = events.find((event) => event.type === "order.completed")!;
  return (
    <div className="max-w-3xl">
      <DocTitle title="Webhooks">
        jwallet calls your server when something happens: an order is paid, a refund lands, a bank opens a dispute.
      </DocTitle>

      <H2>Add an endpoint</H2>
      <P>
        An endpoint is an https address of yours and the <A href="/docs/events">event types</A> it wants. Add one here or on the
        dashboard&apos;s <A href="/dashboard/webhooks">Webhooks</A> page. In the local sandbox plain http and private addresses work too.
      </P>
      <Samples samples={samplesFor(operationById("createWebhookEndpoint"))} label="Create an endpoint in" />
      <P>
        Store the <Ic>secret</Ic> from the answer. No other call returns it.
      </P>

      <H2>What arrives</H2>
      <P>A POST with a JSON body like this one, and four headers.</P>
      <Code title="Body" language="json">
        {JSON.stringify(completed.example, null, 2)}
      </Code>
      <Table
        head={["Header", "What it holds"]}
        rows={[
          [<Ic key="h">JWallet-Signature</Ic>, "When it was signed and the signature"],
          [<Ic key="h">JWallet-Event-Id</Ic>, "The same id as in the body"],
          [<Ic key="h">JWallet-Event-Type</Ic>, "The same type as in the body"],
          [<Ic key="h">JWallet-Delivery-Attempt</Ic>, "1 the first time, then counting up"],
        ]}
      />

      <H2>Handle it</H2>
      <Samples samples={HANDLER} label="Receive webhooks in" />
      <List>
        <li>
          <strong className="font-semibold">Use the raw body.</strong> The signature covers the exact bytes. If your framework parses the
          JSON first and you encode it again, the check fails.
        </li>
        <li>
          <strong className="font-semibold">Work once per event.</strong> The same event can arrive more than once. Save its{" "}
          <Ic>id</Ic> in the same database transaction as the work, and skip an id you already have.
        </li>
        <li>
          <strong className="font-semibold">Expect any order.</strong> A refund&apos;s event can arrive before the order&apos;s. When the
          order matters, retrieve the object and act on what it says now.
        </li>
        <li>
          <strong className="font-semibold">Answer quickly.</strong> Any 2xx within 10 seconds counts as received. Put slow work in a
          queue. Redirects count as failures.
        </li>
      </List>

      <H2>Check the signature yourself</H2>
      <P>
        The client libraries do this for you. Without one: <Ic>JWallet-Signature</Ic> looks like <Ic>{"t=1798531200,v1=5257a8…"}</Ic>.
      </P>
      <ol className="marker:text-muted-foreground my-4 max-w-2xl list-decimal space-y-2 pl-5 leading-7">
        <li>
          Join <Ic>t</Ic>, a dot and the raw body.
        </li>
        <li>
          Compute the HMAC-SHA256 of that with the endpoint&apos;s secret, the whole string, as the key. Write it in lower-case hex.
        </li>
        <li>
          Compare it with <Ic>v1</Ic> using a constant-time comparison.
        </li>
        <li>
          Refuse it when <Ic>t</Ic> is more than five minutes from now, so an old request cannot be replayed.
        </li>
      </ol>

      <H2>When your server is down</H2>
      <P>
        jwallet tries again after 1 minute, then 2, then 4, doubling up to 6 hours between tries. After 20 tries, about three days, it
        stops. Each delivery shows its status and your server&apos;s last answer on the dashboard and through the API, and you can send
        any event again.
      </P>
      <Samples samples={samplesFor(operationById("resendWebhookEvent"))} label="Send an event again in" />
      <P>After a long outage, send everything that ran out of tries in one go.</P>
      <Samples samples={samplesFor(operationById("resendFailedWebhookEvents"))} label="Resend everything that failed in" />

      <H2>Change the secret</H2>
      <P>
        Create a second endpoint with the same address, and pass both secrets to the library while events signed with either arrive. Then
        disable the first endpoint. During the overlap each event arrives twice with the same <Ic>id</Ic>, which your handler already
        ignores.
      </P>

      <H2>Test your handler</H2>
      <P>
        The <A href="/dashboard/webhooks">Webhooks</A> page sends your server any event you pick and shows what it answered. Such an event is
        invented: its body has <Ic>test_event</Ic> set to true and its ids belong to nothing. Answer 2xx and do no work for it. It is
        sent once.
      </P>
      <Samples samples={samplesFor(operationById("sendTestWebhookEvent"))} label="Send a test event in" />
      <P>For your own test suite, each library can sign a body the way jwallet does, so no network is needed.</P>
      <Samples samples={TEST_HEADER} label="Sign a test webhook in" />
      <Note>Never switch the signature check off, not even in a test. Sign the test body instead.</Note>

      <Next
        links={[
          { href: "/docs/events", title: "Event types", text: "All of them, with their fields." },
          { href: "/docs/api/webhook-endpoints", title: "Endpoint reference", text: "Test, list deliveries, resend, disable." },
        ]}
      />
    </div>
  );
}
