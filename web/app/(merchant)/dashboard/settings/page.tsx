import type { Metadata } from "next";
import { ShopMark } from "@/components/brand/ShopMark";
import { ChevronDownIcon, Monitor } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { ClockForm } from "@/components/reports/Clock";
import { Soon } from "@/components/shell/Soon";
import { SalesTax } from "@/components/tax/SalesTax";
import { TeamNotifications } from "@/components/team/TeamPush";
import { NameForm, SignOutDeviceButton, SignOutEverywhereButton } from "@/components/team/settings";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import type { List } from "@/lib/merchant/api";
import { shopCalendar } from "@/lib/reports/api";
import { zoneGroups } from "@/lib/reports/zones";
import type { TaxSettings } from "@/lib/tax";
import { currentTeam, teamApi } from "@/lib/team/api";
import { ago, deviceName, nowUnix } from "@/lib/team/format";
import { roleLabel } from "@/lib/team/roles";
import { can, type Team } from "@/lib/team/team";
import type { Device } from "@/lib/team/types";

export const metadata: Metadata = { title: "Settings" };

export default function SettingsPage() {
  return (
    <>
      <PageHeader title="Settings" description="Your business and its clock, sales tax, your name and where you are signed in." />
      <Soon fallback={<Skeleton className="h-96 rounded-[1.25rem]" />}>
        <WithMerchant>{() => Settings()}</WithMerchant>
      </Soon>
    </>
  );
}

// The kinds their role never gets (Push::Notifications::ROLES in the mailer decides).
const unheard = (team: Team) => [...(can(team, "account.manage") ? [] : ["payouts"]), ...(can(team, "payments.manage") ? [] : ["disputes"])];

const FIRST_DEVICES = 5;

async function Settings() {
  const team = await currentTeam();
  const { organisation, user } = team;
  const [{ data: devices }, tax, { time_zone: timeZone }] = await Promise.all([
    teamApi<List<Device>>("/app/sessions"),
    teamApi<TaxSettings>(`/app/organisations/${organisation.id}/tax?merchant_id=${team.merchantId}`),
    shopCalendar(),
  ]);
  const now = nowUnix();

  return (
    <div className="space-y-12">
      <Card side>
        <CardHeader>
          <CardTitle>Business</CardTitle>
          <CardDescription>What buyers see at checkout.</CardDescription>
        </CardHeader>
        <CardContent className="space-y-6">
          {can(team, "account.manage") ? (
            <>
              <NameForm kind="business" name={organisation.name} />
              <ClockForm timeZone={timeZone} groups={zoneGroups(new Date())} />
            </>
          ) : (
            <div className="flex items-center gap-3">
              <ShopMark name={organisation.name} />
              <div className="min-w-0">
                <p className="truncate font-medium">{organisation.name}</p>
                <p className="text-muted-foreground text-sm">Owners and admins can rename it.</p>
              </div>
            </div>
          )}
        </CardContent>
      </Card>
      <Card side>
        <CardHeader>
          <CardTitle>You</CardTitle>
          <CardDescription className="break-all">
            {user.email}, {roleLabel(organisation.role).toLowerCase()}
          </CardDescription>
        </CardHeader>
        <CardContent>
          <NameForm kind="you" name={user.name} />
        </CardContent>
      </Card>
      <Card id="tax" side className="scroll-mt-6">
        <CardHeader>
          <CardTitle>Sales tax</CardTitle>
          <CardDescription>Worked out on every sale and shown on receipts.</CardDescription>
        </CardHeader>
        <SalesTax tax={tax} mayEdit={can(team, "account.manage")} />
      </Card>
      <Card side>
        <CardHeader>
          <CardTitle>Notifications</CardTitle>
          <CardDescription>On your phone or computer, for you alone. Colleagues choose their own.</CardDescription>
        </CardHeader>
        <CardContent className="-mx-4">
          <TeamNotifications userId={user.id} hidden={unheard(team)} />
        </CardContent>
      </Card>
      <Card side>
        <CardHeader>
          <CardTitle>Where you are signed in</CardTitle>
          <CardDescription>Sign out anything you do not recognise. It takes effect within seconds.</CardDescription>
        </CardHeader>
        <div>
          <Devices devices={devices.slice(0, FIRST_DEVICES)} now={now} />
          {devices.length > FIRST_DEVICES && (
            <details className="group border-t">
              <summary className="focus-visible:ring-ring/50 flex cursor-pointer list-none items-center justify-between rounded-lg py-4 font-medium outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
                {devices.length - FIRST_DEVICES} more
                <ChevronDownIcon className="text-muted-foreground size-5 transition-transform group-open:rotate-180 motion-reduce:transition-none" aria-hidden />
              </summary>
              <Devices devices={devices.slice(FIRST_DEVICES)} now={now} />
            </details>
          )}
        </div>
        {devices.length > 1 && (
          <CardFooter className="border-t pt-5">
            <SignOutEverywhereButton />
          </CardFooter>
        )}
      </Card>
    </div>
  );
}

function Devices({ devices, now }: { devices: Device[]; now: number }) {
  return (
    <ul className="divide-y">
      {devices.map((device) => (
        <li key={device.id} className="flex items-center gap-4 py-4 first:pt-0">
          <Monitor className="text-muted-foreground hidden size-5 shrink-0 sm:block" />
          <div className="min-w-0 flex-1">
            <p className="flex flex-wrap items-center gap-2 font-medium">
              {deviceName(device.user_agent)}
              {device.current && <Badge variant="secondary">This device</Badge>}
            </p>
            <p className="text-muted-foreground truncate text-sm">
              {device.ip && `${device.ip}, `}
              {device.current ? "active now" : `last active ${ago(device.last_seen, now).toLowerCase()}`}
            </p>
          </div>
          {!device.current && <SignOutDeviceButton deviceId={device.id} device={deviceName(device.user_agent)} />}
        </li>
      ))}
    </ul>
  );
}
