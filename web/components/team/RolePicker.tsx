"use client";

import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { assignableRoles } from "@/lib/team/roles";
import type { Role } from "@/lib/team/types";

// Every role with what it can do, so nobody has to look that up.
export function RolePicker({ actorRole, defaultValue }: { actorRole: Role; defaultValue: Role }) {
  return (
    <fieldset className="grid gap-2">
      <legend className="mb-2 text-sm font-medium">Role</legend>
      <RadioGroup name="role" defaultValue={defaultValue} className="gap-1.5">
        {assignableRoles(actorRole).map((role) => (
          <label
            key={role.value}
            className="has-data-[state=checked]:border-primary has-data-[state=checked]:bg-accent/50 hover:bg-accent/40 flex cursor-pointer items-center gap-3 rounded-xl border px-3.5 py-2.5 transition-colors"
          >
            <RadioGroupItem value={role.value} aria-label={role.label} />
            <span className="min-w-0">
              <span className="block text-sm font-medium">{role.label}</span>
              <span className="text-muted-foreground block text-xs">{role.description}</span>
            </span>
          </label>
        ))}
      </RadioGroup>
    </fieldset>
  );
}
