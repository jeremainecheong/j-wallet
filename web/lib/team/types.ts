// Team accounts as the dashboard's API returns them. Times are Unix seconds.
export type Role = "owner" | "admin" | "developer" | "support" | "viewer" | "manager" | "cashier";
export type Permission = "business.view" | "till.sell" | "location.run" | "payments.manage" | "developers.manage" | "customers.manage" | "account.manage" | "team.manage" | "billing.manage" | "payouts.manage" | "owners.manage";
export type Mode = "test" | "live";

export type User = { id: string; email: string; name: string };

export type Organisation = {
  id: string;
  name: string;
  role: Role;
  permissions: Permission[];
  test_merchant: string | null;
  live_merchant: string | null;
  live_open: boolean;
  /** Where a manager or cashier may be, by id. Null for everywhere. */
  locations: string[] | null;
};

export type Invite = {
  id: string;
  organisation?: string;
  organisation_name?: string;
  email: string;
  role: Role;
  /** Left out for everywhere. */
  locations?: string[];
  inviter?: string;
  created: number;
  expires_at: number;
  /** Only in the sandbox, so the link can be shared without a mailbox. */
  dev_token?: string;
};

export type Profile = { user: User; organisations: Organisation[]; invites: Invite[] };

export type Member = { id: string; email: string; name: string; role: Role; joined: number; last_sign_in: number | null; locations: string[] | null };

export type ApiKey = { id: string; name: string; prefix: string; created: number; last_used: number | null; expires_at: number | null };

export type Device = { id: string; user_agent: string; ip: string; current: boolean; created: number; last_seen: number };

export type HistoryEvent = {
  id: string;
  action: string;
  target: string;
  detail: Record<string, unknown>;
  actor: string;
  created: number;
};
