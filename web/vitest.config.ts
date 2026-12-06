import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

// Unit tests resolve the same "@/..." imports as the app.
export default defineConfig({
  resolve: { alias: { "@": fileURLToPath(new URL(".", import.meta.url)) } },
});
