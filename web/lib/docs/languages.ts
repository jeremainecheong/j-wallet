// The languages samples come in. On its own so the browser does not load the API description with it.
export const LANGUAGES = [
  { id: "curl", label: "curl" },
  { id: "typescript", label: "TypeScript" },
  { id: "python", label: "Python" },
  { id: "ruby", label: "Ruby" },
] as const;

export type Language = (typeof LANGUAGES)[number]["id"];
