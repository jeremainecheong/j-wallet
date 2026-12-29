import type { Metadata } from "next";
import { Suspense } from "react";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { KeyActions, NewKeyDialog } from "@/components/team/keys";
import { RoleNotice } from "@/components/team/RoleNotice";
import { Badge } from "@/components/ui/badge";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import type { List } from "@/lib/merchant/api";
import { currentTeam, teamApi } from "@/lib/team/api";
import { ago, day, nowUnix, until } from "@/lib/team/format";
import { can } from "@/lib/team/team";
import type { ApiKey, Organisation } from "@/lib/team/types";

export const metadata: Metadata = { title: "API keys" };

export default function ApiKeysPage() {
  return (
    <>
      <PageHeader
        title="API keys"
        description="Your website or app uses a key to create orders and refunds for you. Test keys never touch real money."
      />
      <Suspense fallback={<Skeleton className="h-80 rounded-2xl" />}>
        <WithMerchant>{() => Keys()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Keys() {
  const team = await currentTeam();
  if (!can(team, "developers.manage")) return <RoleNotice>Only owners, admins and developers can see API keys.</RoleNotice>;
  const { organisation } = team;
  const live = organisation.live_open ? organisation.live_merchant : null;
  const [testKeys, liveKeys] = await Promise.all([list(organisation, organisation.test_merchant), list(organisation, live)]);

  return (
    <div className="space-y-6">
      {organisation.test_merchant && (
        <KeyCard title="Test keys" description="For building and trying things out." keys={testKeys} merchantId={organisation.test_merchant} />
      )}
      {live ? (
        <KeyCard title="Live keys" description="These move real money. Keep them safe." keys={liveKeys} merchantId={live} />
      ) : (
        <Card>
          <CardHeader>
            <CardTitle>Live keys</CardTitle>
            <CardDescription className="max-w-prose">
              Live payments are not open yet. When they are, you create a live key here and swap it in; nothing else about your setup
              changes.
            </CardDescription>
          </CardHeader>
        </Card>
      )}
    </div>
  );
}

async function list(organisation: Organisation, merchantId: string | null): Promise<ApiKey[]> {
  if (!merchantId) return [];
  const { data } = await teamApi<List<ApiKey>>(`/app/organisations/${organisation.id}/api_keys?merchant_id=${merchantId}`);
  return data;
}

function KeyCard({ title, description, keys, merchantId }: { title: string; description: string; keys: ApiKey[]; merchantId: string }) {
  const now = nowUnix();
  return (
    <Card className="gap-2 pb-2">
      <CardHeader>
        <CardTitle>{title}</CardTitle>
        <CardDescription>{description}</CardDescription>
        {keys.length > 0 && (
          <CardAction>
            <NewKeyDialog merchantId={merchantId} />
          </CardAction>
        )}
      </CardHeader>
      {keys.length === 0 ? (
        <CardContent className="flex flex-col items-center gap-4 py-10 text-center">
          <p className="text-muted-foreground text-sm">No keys yet. Create one to connect your website or app.</p>
          <NewKeyDialog merchantId={merchantId} label="Create your first key" />
        </CardContent>
      ) : (
        <ul className="divide-y">
          {keys.map((key) => (
            <li key={key.id} className="flex flex-col gap-3 px-6 py-4 sm:flex-row sm:items-center sm:gap-4">
              <div className="min-w-0 flex-1">
                <p className="flex flex-wrap items-center gap-2 font-medium">
                  <span className="truncate">{key.name}</span>
                  {key.expires_at && <Badge variant="warning">Stops {until(key.expires_at, now)}</Badge>}
                </p>
                <p className="text-muted-foreground truncate font-mono text-xs">{key.prefix}…</p>
              </div>
              <div className="text-muted-foreground text-xs sm:w-40">
                <p>{key.last_used ? `Used ${ago(key.last_used, now).toLowerCase()}` : "Not used yet"}</p>
                <p>Created {day(key.created)}</p>
              </div>
              <KeyActions apiKey={key} merchantId={merchantId} />
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}
