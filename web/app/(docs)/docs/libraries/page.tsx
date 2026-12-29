import type { Metadata } from "next";
import { Samples } from "@/components/docs/Code";
import { DocTitle, H2, Ic, List, Next, P, Table } from "@/components/docs/prose";
import { INSTALL, LIST_ALL } from "@/lib/docs/guides";

export const metadata: Metadata = { title: "Client libraries", description: "jwallet for TypeScript, Python and Ruby." };

export default function Libraries() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Client libraries">Small libraries for TypeScript, Python and Ruby with the same methods in each. None pulls in anything else.</DocTitle>
      <H2>Install</H2>
      <P>
        They live in the repository&apos;s <Ic>sdks</Ic> folder and are not on npm, PyPI or RubyGems yet, so install them from there.
      </P>
      <Samples samples={{ typescript: INSTALL.typescript, python: INSTALL.python, ruby: INSTALL.ruby }} label="Install for" />
      <Table
        head={["Library", "Needs", "Answers are"]}
        rows={[
          ["TypeScript", "Node 20 or later", "Typed objects"],
          ["Python", "Python 3.11 or later", "Typed dictionaries"],
          ["Ruby", "Ruby 3.2 or later", "Objects: order.status or order[:status]"],
        ]}
      />
      <H2>What they do for you</H2>
      <List>
        <li>Send your key and the API version with every request.</li>
        <li>Retry a lost connection, a 429 or a 5xx twice, waiting a little longer each time, with the same idempotency key.</li>
        <li>Raise a specific error for each kind of refusal, with its code, parameter and request id.</li>
        <li>Check webhook signatures.</li>
        <li>Walk through lists page by page.</li>
      </List>
      <Samples samples={LIST_ALL} label="List every order in" />
      <H2>Settings</H2>
      <Table
        head={["Setting", "Default"]}
        rows={[
          ["API key", <Ic key="k">JWALLET_API_KEY</Ic>],
          [
            "Base URL",
            <span key="b">
              <Ic>JWALLET_BASE_URL</Ic>, or the local sandbox at <Ic>http://localhost:3001</Ic>
            </span>,
          ],
          ["Retries", "2"],
          ["Timeout", "30 seconds a try"],
        ]}
      />
      <P>Use them on your server only. A key in a browser or an app is a key anyone can read.</P>
      <Next
        links={[
          { href: "/docs/quickstart", title: "Quickstart", text: "Use one to take a payment." },
          { href: "/docs/errors", title: "Errors and retries", text: "What can go wrong and what to do about it." },
        ]}
      />
    </div>
  );
}
