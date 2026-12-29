// One JSON line per event on stdout, the same shape the Ruby and Python
// services write (time, level, service, event, trace_id).
import { trace } from "@opentelemetry/api";

const EMAIL = /[^\s@"'<>]+@[^\s@"'<>]+\.[^\s@"'<>]+/g;
const SECRET = /\b(?:sk|rk|pk|whsec)_[A-Za-z0-9_]+|\bBearer\s+\S+|\b[\w-]+_secret_[\w-]+/g;
const LONG_NUMBER = /\b\d(?:[ -]?\d){7,}\b/g;

export const redact = (text: string) =>
  text.replace(SECRET, "[secret]").replace(EMAIL, "[email]").replace(LONG_NUMBER, "[number]");

export function errorLine(event: string, error: unknown, fields: Record<string, string | undefined> = {}): string {
  const span = trace.getActiveSpan()?.spanContext();
  const digest = typeof error === "object" && error !== null && "digest" in error ? String(error.digest) : undefined;
  return JSON.stringify({
    time: new Date().toISOString(),
    level: "error",
    service: "web",
    event,
    trace_id: span?.traceId,
    span_id: span?.spanId,
    error: error instanceof Error ? error.name : typeof error,
    message: redact(error instanceof Error ? error.message : String(error)).slice(0, 500),
    digest,
    ...fields,
  });
}
