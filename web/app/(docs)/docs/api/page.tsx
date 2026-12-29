import type { Metadata } from "next";
import { Code, Samples } from "@/components/docs/Code";
import { A, DocTitle, H2, Ic, Next, P } from "@/components/docs/prose";
import { LIST_ALL } from "@/lib/docs/guides";
import { exampleOf, version } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "How the API works", description: "Keys, amounts, lists, versions and limits." };

export default function ApiBasics() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="How the API works">Plain HTTP and JSON. What is on this page holds for every endpoint.</DocTitle>

      <H2>Base URL</H2>
      <P>
        The local sandbox answers at <Ic>http://localhost:3001</Ic>. A machine-readable description of the whole API is at{" "}
        <a href="/openapi.json" className="decoration-foreground/40 font-medium underline underline-offset-4">
          openapi.json
        </a>{" "}
        (OpenAPI 3.1).
      </P>

      <H2>Authentication</H2>
      <P>
        Send your secret key as a bearer token. It also works as the username in basic authentication, which is what curl&apos;s{" "}
        <Ic>-u</Ic> sends.
      </P>
      <Code title="Terminal">{`curl http://localhost:3001/v1/balance -H "Authorization: Bearer $JWALLET_API_KEY"`}</Code>
      <P>A key only sees its own shop. Asking for someone else&apos;s order gives the same 404 as one that does not exist.</P>

      <H2>Requests and amounts</H2>
      <P>
        Send JSON, or form fields if that is easier. Amounts are whole numbers in the smallest unit of the currency: 4200 with{" "}
        <Ic>usd</Ic> is $42.00. Times are Unix seconds, except inside some <A href="/docs/events">events</A>.
      </P>

      <H2>Lists</H2>
      <P>
        Lists come newest first, 10 at a time. Ask for up to 100 with <Ic>limit</Ic>. While <Ic>has_more</Ic> is true, pass the last id
        you have as <Ic>starting_after</Ic> to get the next page. Orders created meanwhile do not shift the pages.
      </P>
      <Code title="Answer" language="json">
        {JSON.stringify({ object: "list", url: "/v1/orders", has_more: true, data: [exampleOf({ $ref: "#/components/schemas/Order" })] }, null, 2)}
      </Code>
      <P>The libraries can follow the pages for you.</P>
      <Samples samples={LIST_ALL} label="List every order in" />

      <H2>Versions</H2>
      <P>
        Versions are dates, and the current one is <Ic>{version}</Ic>. Send it as <Ic>JWallet-Version</Ic> to pin what you tested with;
        the libraries do. Without the header you get the latest version. Every answer names the version it is in.
      </P>
      <P>
        A new version comes out only when something you rely on would change or go away. New fields, endpoints and event types can appear in
        the current version, so ignore what you do not know.
      </P>

      <H2>Limits</H2>
      <P>
        You can make 25 requests a second. Beyond that the answer is a 429 with a <Ic>Retry-After</Ic> header, in seconds. See{" "}
        <A href="/docs/errors">Errors and retries</A>.
      </P>

      <Next
        links={[
          { href: "/docs/errors", title: "Errors and retries", text: "Every error code, and how to repeat a request safely." },
          { href: "/docs/api/orders", title: "Orders", text: "The place to start in the reference." },
        ]}
      />
    </div>
  );
}
