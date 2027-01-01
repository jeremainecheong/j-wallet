"use client";

import Link from "next/link";
import { useState, useSyncExternalStore } from "react";
import { changeRole, inviteMember, leaveTeam, removeMember, withdrawInvite } from "@/app/(merchant)/dashboard/teamActions";
import { Form } from "@/components/Form";
import { Loader2, Mail, Plus } from "@/components/icons";
import { CopyButton } from "@/components/merchant/forms";
import { FormError, useDialogState } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { Location } from "@/lib/merchant/locations";
import { useAction } from "@/lib/reach";
import type { Invite, Member } from "@/lib/team/types";
import { RolePicker } from "./RolePicker";
import { useToastAction } from "./useToastAction";

const noSubscribe = () => () => {};

export function InviteDialog({ managesOwners, locations }: { managesOwners: boolean; locations: Location[] }) {
  const [state, action, pending] = useAction(inviteMember);
  const dialog = useDialogState(state, pending);
  const invite = dialog.shown?.ok ? dialog.shown.invite : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> Invite someone
        </Button>
      </DialogTrigger>
      <DialogContent className="max-h-[calc(100dvh-2rem)] overflow-y-auto sm:max-w-md">
        {invite ? (
          <div className="grid min-w-0 gap-5">
            <DialogHeader>
              <DialogTitle>Invite ready</DialogTitle>
              <DialogDescription>
                We emailed {invite.email} a link to join. It works for 7 days.
                {invite.dev_token && (
                  <>
                    {" "}
                    In the sandbox, find it in the{" "}
                    <Link href={`/inbox?to=${encodeURIComponent(invite.email)}`} target="_blank" className="text-foreground underline underline-offset-4">
                      demo inbox
                    </Link>{" "}
                    or share it yourself:
                  </>
                )}
              </DialogDescription>
            </DialogHeader>
            {invite.dev_token && <InviteLink token={invite.dev_token} />}
            <DialogFooter>
              <Button onClick={dialog.close}>Done</Button>
            </DialogFooter>
          </div>
        ) : (
          <Form action={action} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>Invite someone</DialogTitle>
              <DialogDescription>They join by signing in with this email address.</DialogDescription>
            </DialogHeader>
            <div className="grid gap-2">
              <Label htmlFor="invite-email">Email</Label>
              <Input id="invite-email" name="email" type="email" placeholder="kim@company.com" autoComplete="off" required />
            </div>
            <RolePicker managesOwners={managesOwners} defaultValue="developer" locations={locations} />
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Send invite
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

function InviteLink({ token }: { token: string }) {
  const origin = useSyncExternalStore(
    noSubscribe,
    () => window.location.origin,
    () => "",
  );
  const link = `${origin}/invite/${token}`;
  return (
    <div className="flex min-w-0 items-center gap-2">
      <code className="bg-muted min-w-0 flex-1 truncate rounded-md border px-3 py-2 font-mono text-xs" data-testid="invite-link">
        {link}
      </code>
      <CopyButton value={link} label="Copy link" />
    </div>
  );
}

export function PendingInviteActions({ invite }: { invite: Invite }) {
  const [sent, resend, sending] = useToastAction(inviteMember, `Sent to ${invite.email} again. The earlier link no longer works.`);
  const [withdrawn, withdraw, withdrawing] = useToastAction(withdrawInvite, `Invite for ${invite.email} withdrawn`);
  const busy = sending || withdrawing;
  return (
    <div className="grid gap-2">
      <div className="flex flex-wrap gap-2 sm:justify-end">
        <Form action={resend}>
          <input type="hidden" name="email" value={invite.email} />
          <input type="hidden" name="role" value={invite.role} />
          {invite.locations && <input type="hidden" name="where" value="some" />}
          {invite.locations?.map((id) => <input key={id} type="hidden" name="location" value={id} />)}
          <Button type="submit" size="sm" variant="outline" disabled={busy}>
            {sending ? <Loader2 className="animate-spin" /> : <Mail />} Send again
          </Button>
        </Form>
        <Form action={withdraw}>
          <input type="hidden" name="inviteId" value={invite.id} />
          <Button type="submit" size="sm" variant="ghost" disabled={busy} aria-label={`Withdraw the invite for ${invite.email}`}>
            {withdrawing && <Loader2 className="animate-spin" />} Withdraw
          </Button>
        </Form>
      </div>
      <FormError state={sent} />
      <FormError state={withdrawn} />
      {sent?.ok && sent.invite.dev_token && <InviteLink token={sent.invite.dev_token} />}
    </div>
  );
}

export function MemberDialog({ member, managesOwners, locations }: { member: Member; managesOwners: boolean; locations: Location[] }) {
  const name = member.name || member.email;
  const [state, action, pending] = useToastAction(changeRole, `${name}'s role is saved`);
  const [removed, remove, removing] = useToastAction(removeMember, `${name} is off the team`);
  const [confirming, setConfirming] = useState(false);
  const busy = pending || removing;
  const dialog = useDialogState(state, busy);
  const [handled, setHandled] = useState(state);
  if (state !== handled) {
    setHandled(state);
    if (state?.ok) dialog.close();
  }
  return (
    <Dialog
      open={dialog.open}
      onOpenChange={(next) => {
        setConfirming(false);
        dialog.onOpenChange(next);
      }}
    >
      <DialogTrigger asChild>
        <Button size="sm" variant="outline" aria-label={`Manage ${name}`}>
          Manage
        </Button>
      </DialogTrigger>
      <DialogContent className="max-h-[calc(100dvh-2rem)] overflow-y-auto sm:max-w-md">
        {confirming ? (
          <Form action={remove} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>Remove {name}?</DialogTitle>
              <DialogDescription>
                They lose access within seconds. API keys they created keep working, so replace any key only they should have known.
              </DialogDescription>
            </DialogHeader>
            <input type="hidden" name="memberId" value={member.id} />
            <FormError state={removed} />
            <DialogFooter>
              <Button type="button" variant="outline" disabled={busy} onClick={() => setConfirming(false)}>
                Keep them
              </Button>
              <Button type="submit" variant="destructive" disabled={busy}>
                {removing && <Loader2 className="animate-spin" />}
                Remove from team
              </Button>
            </DialogFooter>
          </Form>
        ) : (
          <Form action={action} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>{name}</DialogTitle>
              <DialogDescription>Changes apply within seconds, wherever they are signed in.</DialogDescription>
            </DialogHeader>
            <input type="hidden" name="memberId" value={member.id} />
            <RolePicker managesOwners={managesOwners} defaultValue={member.role} locations={locations} limitedTo={member.locations} />
            <FormError state={dialog.shown} />
            <DialogFooter className="sm:justify-between">
              <Button type="button" variant="ghost" className="text-destructive hover:text-destructive" disabled={busy} onClick={() => setConfirming(true)}>
                Remove from team
              </Button>
              <Button type="submit" disabled={busy}>
                {pending && <Loader2 className="animate-spin" />}
                Save
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

export function LeaveDialog({ business }: { business: string }) {
  const [state, action, pending] = useAction(leaveTeam);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="ghost">
          Leave
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Leave {business}?</DialogTitle>
            <DialogDescription>You lose access within seconds. Someone on the team has to invite you to come back.</DialogDescription>
          </DialogHeader>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Leave the team
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
