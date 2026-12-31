import type { Metadata } from "next";
import { Code, Samples } from "@/components/docs/Code";
import { DocTitle, H2, Ic, Next, Note, P, Table } from "@/components/docs/prose";
import { CATCH_ERRORS } from "@/lib/docs/guides";
import { exampleOf } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Errors and retries", description: "Every error code, and how to repeat a request safely." };

// status, code, what to do
const CODES: [string, string, string][] = [
  ["400", "parameter_missing", "Add the parameter named in param"],
  ["400", "parameter_invalid", "Fix the parameter named in param, or see message"],
  ["400", "body_invalid", "Send valid JSON, or form fields, with a matching Content-Type"],
  ["400", "idempotency_key_reused", "This key was used with other parameters. Use a new key for a new request"],
  ["400", "idempotency_key_invalid", "Keep the key to 255 characters"],
  ["400", "api_version_invalid", "Send a version that exists, or leave the header out"],
  ["401", "api_key_missing", "Send your key"],
  ["401", "api_key_invalid", "Check the key. It may have been revoked"],
  ["404", "resource_missing", "There is no such object, or it is not yours"],
  ["404", "route_not_found", "Check the path and method"],
  ["409", "order_not_payable", "The order is already paid, being paid or voided"],
  ["409", "sold_out", "The payment link the order came from has none left"],
  ["409", "subscription_not_now", "It ended, is ending or is paused already. Fetch it to see where it stands"],
  ["409", "subscription_payment_under_way", "Wait until the payment has gone through or failed"],
  ["409", "subscription_not_theirs", "The customer paused or ended it, so only they can take that back"],
  ["409", "payment_blocked", "The payment looked like fraud. Ask for another way to pay"],
  ["409", "invoice_not_sent", "Send the invoice first"],
  ["409", "invoice_already_sent", "Only due_on and remind can change now. Cancel it and send a new one"],
  ["409", "invoice_paid", "Nothing is left to pay. Refund a payment instead of cancelling"],
  ["409", "invoice_paying", "A payment is under way. Try again in a minute"],
  ["409", "invoice_cancelled", "Send a new one"],
  ["409", "invoice_reminded_recently", "They heard from you in the last 24 hours. Try again later"],
  ["409", "invoice_limit_reached", "You have sent the most we allow in a day. Try again tomorrow"],
  ["409", "order_not_refundable", "Refund it once it is completed"],
  ["409", "payment_not_refundable", "Nothing is left to refund"],
  ["409", "payment_disputed", "Answer the dispute instead. It decides who gets the money"],
  ["409", "dispute_not_respondable", "The deadline has passed or the evidence was sent"],
  ["409", "merchant_not_eligible", "Finish verification first. See the account's requirements"],
  ["409", "feature_off", "We have paused this feature for your account. What you already sold keeps working. Try again later"],
  ["409", "resend_not_allowed", "The endpoint is disabled or does not take this event"],
  ["409", "contention", "Two requests met. Repeat yours with the same key"],
  ["429", "rate_limit", "Wait as long as Retry-After says"],
  ["503", "service_unavailable", "Wait a second, then repeat with the same key. The first try may have worked"],
  ["500", "internal_error", "Our fault. Repeat with the same key, and tell us the request_id if it stays"],
];

export default function Errors() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Errors and retries">Every failure has the same shape, and every request can be repeated without doing it twice.</DocTitle>

      <H2>The shape</H2>
      <Code title="Answer, with status 400" language="json">
        {JSON.stringify({ error: exampleOf({ $ref: "#/components/schemas/ApiError" }) }, null, 2)}
      </Code>
      <P>
        Decide what to do from <Ic>code</Ic>. The words in <Ic>message</Ic> are for you, not your buyers, and can change. Quote{" "}
        <Ic>request_id</Ic> when you ask for help; every answer also has it in the <Ic>X-Request-Id</Ic> header.
      </P>
      <Samples samples={CATCH_ERRORS} label="Handle errors in" />

      <H2>Repeating a request safely</H2>
      <P>
        When a connection drops, you cannot know whether the refund went through. Send an <Ic>Idempotency-Key</Ic> with every POST and you
        do not need to: a repeat with the same key and parameters returns the first result instead of refunding again.
      </P>
      <P>
        Make the key from something you already store, such as your own order number, so it survives a restart. The libraries add a random
        key when you give none. That covers their own retries, but not yours after a crash.
      </P>
      <Note>
        A refused payment or refund uses up its key: a repeat gets the same refusal, even after you have fixed the cause. That way a copy that was held
        up on the way can never go through once you have been told no. Send the next attempt with a new key.
      </Note>

      <H2>What to repeat</H2>
      <Table
        head={["What happened", "Repeat it?"]}
        rows={[
          ["No answer, or a 5xx", "Yes, with the same key"],
          ["429", "Yes, after Retry-After"],
          ["409 with contention", "Yes, with the same key"],
          ["Any other 4xx", "No. The answer will not change until the request does"],
        ]}
      />
      <P>The libraries already do this, twice, before they raise an error.</P>

      <H2>All codes</H2>
      <Table head={["Status", "Code", "What to do"]} rows={CODES.map(([status, code, text]) => [status, <Ic key={code}>{code}</Ic>, text])} />
      <P>
        A declined card is not an error here. The request worked, and the card payment&apos;s <Ic>status</Ic> and <Ic>failure_code</Ic> say
        what the bank answered.
      </P>

      <Next
        links={[
          { href: "/docs/webhooks", title: "Webhooks", text: "Hear about results instead of asking." },
          { href: "/docs/libraries", title: "Client libraries", text: "Retries and error classes, ready made." },
        ]}
      />
    </div>
  );
}
