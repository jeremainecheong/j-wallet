// The lines a shop pastes into its website: one buy button from public/embed/v1.js.
export const LOOKS = [
  { value: "dark", label: "Dark" },
  { value: "light", label: "Light" },
  { value: "outline", label: "Outline" },
] as const;
export const SHAPES = [
  { value: "pill", label: "Round" },
  { value: "rounded", label: "Soft" },
  { value: "square", label: "Square" },
] as const;
export const LAYOUTS = [
  { value: "button", label: "Just the button" },
  { value: "card", label: "With name and price" },
] as const;

export type ButtonStyle = {
  look: (typeof LOOKS)[number]["value"];
  shape: (typeof SHAPES)[number]["value"];
  layout: (typeof LAYOUTS)[number]["value"];
  label: string;
  // Where buyers go after paying. Empty: they stay on the page.
  successUrl: string;
};

export const PLAIN: ButtonStyle = { look: "dark", shape: "pill", layout: "button", label: "", successUrl: "" };

const escape = (text: string) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Only what differs from the plain button, so most snippets are short.
export function attributes(style: ButtonStyle): Record<string, string> {
  return {
    ...(style.look !== PLAIN.look && { look: style.look }),
    ...(style.shape !== PLAIN.shape && { shape: style.shape }),
    ...(style.layout !== PLAIN.layout && { layout: style.layout }),
    ...(style.successUrl && { "success-url": style.successUrl }),
  };
}

export function snippet(origin: string, code: string, style: ButtonStyle): string {
  const extra = Object.entries(attributes(style)).map(([name, value]) => ` ${name}="${escape(value)}"`);
  return [
    `<script async src="${origin}/embed/v1.js"></script>`,
    `<jwallet-button link="${escape(code)}"${extra.join("")}>`,
    `  <a href="${origin}/pay/${escape(code)}">${escape(style.label.trim() || "Buy now")}</a>`,
    `</jwallet-button>`,
  ].join("\n");
}
