// Server start-up hook. Traces are sent only when OTEL_EXPORTER_OTLP_ENDPOINT
// is set (see observability/README.md); errors are always logged as JSON.
import type { Instrumentation } from "next";
import { errorLine } from "./lib/serverLog";

export async function register() {
  if (process.env.NEXT_RUNTIME !== "nodejs" || !process.env.OTEL_EXPORTER_OTLP_ENDPOINT) return;
  const { registerOTel } = await import("@vercel/otel");
  // Trace headers go to our own API only, never to a third party.
  const ownApis = [process.env.EDGE_API_URL ?? "http://localhost:3001", process.env.OPS_API_URL].filter((url) => !!url);
  registerOTel({
    serviceName: process.env.OTEL_SERVICE_NAME ?? "web",
    instrumentationConfig: { fetch: { propagateContextUrls: ownApis as string[] } },
  });
}

// The route pattern is logged, not the requested path: a path can carry ids
// or a query string that belongs to a buyer.
export const onRequestError: Instrumentation.onRequestError = (error, request, context) => {
  console.error(errorLine("request_failed", error, { method: request.method, route: context.routePath, kind: context.routeType }));
};
