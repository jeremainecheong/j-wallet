"use client";

import Link from "next/link";
import { useTransition } from "react";
import { toast } from "sonner";
import { signOut } from "@/app/(account)/actions";
import { openBusiness } from "@/app/(merchant)/dashboard/teamActions";
import { ShopMark } from "@/components/brand/ShopMark";
import { BookOpen, Check, ChevronUpIcon, Loader2, LogOut, Mail, Plus, Settings } from "@/components/icons";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { reach } from "@/lib/reach";
import { roleLabel } from "@/lib/team/roles";
import { can, type Team } from "@/lib/team/team";

// Which business is open, switching between them, and signing out. A full row
// in the sidebar, just the coin in the phone's top bar. The menu is closed by the time the server answers, so the row turns.
export function BusinessMenu({ team, compact }: { team: Team; compact?: boolean }) {
  const { organisation, organisations, user, mode, invites, merchantId } = team;
  const [going, go] = useTransition();
  const leave = (how: () => Promise<void>) =>
    go(async () => {
      const unheard = await reach(how);
      if (unheard) toast.error(unheard.error);
    });
  const open = (merchant: string) => leave(() => openBusiness(merchant));

  return (
    <DropdownMenu>
      <DropdownMenuTrigger
        aria-busy={going || undefined}
        aria-label={compact ? `${organisation.name}: business and account menu` : undefined}
        className={
          compact
            ? "focus-visible:ring-ring/50 grid size-9 place-items-center rounded-full outline-none focus-visible:ring-[3px]"
            : "hover:bg-sidebar-accent data-[state=open]:bg-sidebar-accent focus-visible:ring-ring/50 flex w-full items-center gap-3 rounded-2xl p-2 text-left transition-colors outline-none focus-visible:ring-[3px]"
        }
      >
        {compact && going ? <Loader2 className="size-5 animate-spin" /> : <ShopMark name={organisation.name} className={compact ? "size-8 text-sm" : "size-9 text-[0.95rem]"} />}
        {!compact && (
          <>
            <span className="min-w-0 flex-1">
              <span className="block truncate text-sm font-medium">{organisation.name}</span>
              <span className="text-muted-foreground block truncate text-xs">{user.name || user.email}</span>
            </span>
            {going ? <Loader2 className="size-4 shrink-0 animate-spin" /> : <ChevronUpIcon className="text-sidebar-foreground/60 size-4 shrink-0" aria-hidden />}
            <span className="sr-only">Business and account menu</span>
          </>
        )}
      </DropdownMenuTrigger>
      <DropdownMenuContent align={compact ? "end" : "start"} side={compact ? "bottom" : "top"} className="w-64 rounded-xl p-1.5">
        <DropdownMenuLabel className="text-muted-foreground truncate text-xs font-normal">{user.email}</DropdownMenuLabel>
        {organisations.map((o) => (
          <DropdownMenuItem key={o.id} className="gap-3 rounded-lg py-2" onSelect={() => o.test_merchant && o.id !== organisation.id && open(o.test_merchant)}>
            <ShopMark name={o.name} className="size-7 text-xs" />
            <span className="min-w-0 flex-1">
              <span className="block truncate font-medium">{o.name}</span>
              <span className="text-muted-foreground block text-xs">{roleLabel(o.role)}</span>
            </span>
            {o.id === organisation.id && <Check aria-label="Open now" />}
          </DropdownMenuItem>
        ))}
        {organisation.live_open && organisation.live_merchant && organisation.test_merchant && (
          <>
            <DropdownMenuSeparator />
            {[
              { label: "Test mode", id: organisation.test_merchant, on: mode === "test" },
              { label: "Live mode", id: organisation.live_merchant, on: mode === "live" },
            ].map((m) => (
              <DropdownMenuItem key={m.label} className="rounded-lg py-2" onSelect={() => m.id !== merchantId && open(m.id)}>
                <span className="flex-1">{m.label}</span>
                {m.on && <Check aria-label="On" />}
              </DropdownMenuItem>
            ))}
          </>
        )}
        <DropdownMenuSeparator />
        {invites.length > 0 && (
          <DropdownMenuItem asChild className="rounded-lg py-2">
            <Link href="/welcome">
              <Mail /> {invites.length === 1 ? `Invite from ${invites[0].organisation_name ?? "a team"}` : `${invites.length} invites`}
            </Link>
          </DropdownMenuItem>
        )}
        <DropdownMenuItem asChild className="rounded-lg py-2">
          <Link href="/welcome">
            <Plus /> Add a business
          </Link>
        </DropdownMenuItem>
        {can(team, "business.view") && (
          <DropdownMenuItem asChild className="rounded-lg py-2">
            <Link href="/dashboard/settings">
              <Settings /> Settings
            </Link>
          </DropdownMenuItem>
        )}
        <DropdownMenuItem asChild className="rounded-lg py-2">
          <Link href="/help#shops">
            <BookOpen /> Help
          </Link>
        </DropdownMenuItem>
        <DropdownMenuItem className="rounded-lg py-2" onSelect={() => leave(signOut)}>
          <LogOut /> Sign out
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
