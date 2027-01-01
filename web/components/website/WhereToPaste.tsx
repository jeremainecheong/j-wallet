import { ChevronDownIcon } from "@/components/icons";

const PLACES: { name: string; steps: string[]; note?: string }[] = [
  { name: "WordPress", steps: ["Edit the page and add a block.", "Choose Custom HTML and paste.", "Press Update."], note: "Running a WooCommerce shop? The plugin further down adds jwallet to its checkout instead." },
  { name: "Squarespace", steps: ["Edit the page and add a Code block.", "Leave it on HTML, turn off Display source, and paste.", "Save."], note: "Code blocks that hold scripts need a Squarespace plan that includes them." },
  { name: "Wix", steps: ["In the editor choose Add, then Embed code, then Embed HTML.", "Paste, and stretch the box around the button.", "Publish."], note: "Wix keeps pasted code in a small frame, so the checkout opens in a new tab there." },
  { name: "Shopify", steps: ["Open the theme editor on the page.", "Add a Custom liquid section and paste.", "Save."], note: "This sells beside your Shopify checkout, not inside it. Orders appear here, not in Shopify." },
  { name: "Webflow", steps: ["Drag a Code Embed onto the page.", "Paste, then save and close.", "Publish. It shows on the published site, not in the designer."] },
  { name: "Your own pages", steps: ["Paste it into the HTML where the button should be.", "Selling more than one thing? The first line is needed only once a page."], note: "If the site sends a Content-Security-Policy, the guide lists the three entries to add." },
];

export function WhereToPaste() {
  return (
    <div className="divide-y border-y">
      {PLACES.map(({ name, steps, note }) => (
        <details key={name} name="where-to-paste" className="group">
          <summary className="focus-visible:ring-ring/50 flex cursor-pointer list-none items-center justify-between rounded-lg py-5 text-lg font-semibold tracking-tight outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
            {name}
            <ChevronDownIcon className="text-muted-foreground size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none" aria-hidden />
          </summary>
          <ol className="text-muted-foreground max-w-xl list-decimal space-y-1.5 pb-6 pl-5">
            {steps.map((step) => (
              <li key={step}>{step}</li>
            ))}
          </ol>
          {note && <p className="-mt-3 max-w-xl pb-6 text-sm text-pretty">{note}</p>}
        </details>
      ))}
    </div>
  );
}
