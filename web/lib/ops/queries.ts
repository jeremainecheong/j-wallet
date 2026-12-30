// GraphQL operations and result types for the ops console. The schema is
// Jwallet::Ops::Schema in ruby/gems/jwallet-ops. Money is a string of integer
// minor units; times are ISO 8601 strings.

export type ReconStatus = "OPEN" | "RESOLVED" | "ALL";

export type ReconException = {
  id: string;
  kind: string;
  source: string | null;
  reference: string;
  internalId: string | null;
  stripeId: string | null;
  amountMinor: string | null;
  currency: string | null;
  detail: unknown;
  owner: string;
  openedAt: string;
  ageSeconds: number;
  lastSeenAt: string | null;
  resolvedAt: string | null;
  resolution: string | null;
  resolvedBy: string | null;
  note: string | null;
};

export type ReconRun = {
  id: string;
  runType: string;
  status: string;
  windowStart: string | null;
  windowEnd: string | null;
  createdAt: string;
  finishedAt: string | null;
  error: string | null;
  stats: Record<string, unknown> | null;
};

export type ReconPageData = {
  reconExceptions: ReconException[];
  reconSummary: {
    byKind: { currency: string | null; kind: string; count: number; valueMinor: string }[];
    byAge: { bucket: string; currency: string | null; count: number; valueMinor: string }[];
    oldestOpenedAt: string | null;
  };
  reconRuns: ReconRun[];
};

export const RECON_PAGE = /* GraphQL */ `
  query ReconPage($status: ReconStatus, $kind: String, $owner: String, $currency: String) {
    reconExceptions(status: $status, kind: $kind, owner: $owner, currency: $currency, limit: 200) {
      id kind source reference internalId stripeId amountMinor currency detail owner
      openedAt ageSeconds lastSeenAt resolvedAt resolution resolvedBy note
    }
    reconSummary {
      byKind { currency kind count valueMinor }
      byAge { bucket currency count valueMinor }
      oldestOpenedAt
    }
    reconRuns(limit: 10) { id runType status windowStart windowEnd createdAt finishedAt error stats }
  }
`;

export type DisputeSummary = {
  id: string;
  stripeDisputeId: string;
  paymentId: string | null;
  merchantId: string | null;
  merchantName: string | null;
  amountMinor: string;
  currency: string;
  reason: string | null;
  status: string;
  disposition: string | null;
  open: boolean;
  evidenceDueBy: string | null;
  openedAt: string;
  closedAt: string | null;
};

export const DISPUTES_PAGE = /* GraphQL */ `
  query DisputesPage($statuses: [String!], $openOnly: Boolean) {
    disputes(statuses: $statuses, openOnly: $openOnly, limit: 200) {
      id stripeDisputeId paymentId merchantId merchantName amountMinor currency reason status disposition open
      evidenceDueBy openedAt closedAt
    }
  }
`;

export type DisputeDetail = DisputeSummary & {
  stripeChargeId: string | null;
  stripePaymentIntentId: string | null;
  evidence: unknown;
  evidenceSubmittedAt: string | null;
  updatedAt: string | null;
  events: {
    id: string;
    kind: string;
    fromStatus: string | null;
    toStatus: string | null;
    actor: string | null;
    stripeEventId: string | null;
    detail: unknown;
    createdAt: string;
  }[];
  movements: {
    id: string;
    kind: string;
    amountMinor: string;
    currency: string;
    journalId: string | null;
    holdId: string | null;
    createdAt: string;
  }[];
};

export const DISPUTE_DETAIL = /* GraphQL */ `
  query DisputeDetail($id: ID!) {
    dispute(id: $id) {
      id stripeDisputeId stripeChargeId stripePaymentIntentId paymentId merchantId merchantName amountMinor currency
      reason status disposition open evidence evidenceSubmittedAt evidenceDueBy openedAt closedAt updatedAt
      events { id kind fromStatus toStatus actor stripeEventId detail createdAt }
      movements { id kind amountMinor currency journalId holdId createdAt }
    }
  }
`;

export type Journal = {
  id: string;
  kind: string;
  referenceType: string;
  referenceId: string;
  reversesJournalId: string | null;
  createdAt: string;
  balanced: boolean;
  postings: {
    id: string;
    amountMinor: string;
    currency: string;
    account: { id: string; ownerType: string; ownerId: string | null; ownerName: string | null; purpose: string };
  }[];
};

export type LedgerLookupData = {
  ledgerLookup: { query: string; referenceType: string | null; referenceId: string | null; journals: Journal[] };
};

export const LEDGER_LOOKUP = /* GraphQL */ `
  query LedgerLookup($query: String!) {
    ledgerLookup(query: $query) {
      query referenceType referenceId
      journals {
        id kind referenceType referenceId reversesJournalId createdAt balanced
        postings { id amountMinor currency account { id ownerType ownerId ownerName purpose } }
      }
    }
  }
`;

export type Operator = { id: string; email: string; name: string; role: "VIEWER" | "OPERATOR" | "ADMIN" };

export const CURRENT_OPERATOR = /* GraphQL */ `
  query CurrentOperator {
    operator { id email name role }
  }
`;

export type AuditEvent = {
  id: string;
  occurredAt: string;
  actorType: string;
  actorId: string | null;
  actorName: string | null;
  action: string;
  target: string | null;
  ip: string | null;
  details: Record<string, unknown> | null;
};

export const AUDIT_PAGE = /* GraphQL */ `
  query AuditPage($action: String, $actorId: String, $pageViews: Boolean!) {
    auditEvents(action: $action, actorId: $actorId, pageViews: $pageViews, limit: 200) {
      id occurredAt actorType actorId actorName action target ip details
    }
  }
`;

export type TimelineEvent = {
  type: string;
  id: string;
  at: string;
  amountMinor: string | null;
  rewardMinor: string | null;
  currency: string | null;
  status: string | null;
  reason: string | null;
  note: string | null;
  actorName: string | null;
  orderId: string | null;
  orderReference: string | null;
  merchantId: string | null;
  merchantName: string | null;
  personId: string | null;
};

export type TimelineData = { customerTimeline: { events: TimelineEvent[]; nextCursor: string | null } };

export const CUSTOMER_TIMELINE = /* GraphQL */ `
  query CustomerTimeline($kind: CustomerKind!, $id: ID!, $group: TimelineGroup, $cursor: String) {
    customerTimeline(kind: $kind, id: $id, group: $group, cursor: $cursor) {
      events {
        type id at amountMinor rewardMinor currency status reason note actorName orderId orderReference merchantId merchantName personId
      }
      nextCursor
    }
  }
`;

export type StatusCheck = { name: string; level: string; reading: string; causes: string[]; checkedAt: string };

export const STATUS_CHECKS = /* GraphQL */ `
  query StatusChecks {
    statusChecks { name level reading causes checkedAt }
  }
`;
