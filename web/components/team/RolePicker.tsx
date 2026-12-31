"use client";

import { useState } from "react";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import type { Location } from "@/lib/merchant/locations";
import { assignableRoles, worksAtLocations } from "@/lib/team/roles";
import type { Role } from "@/lib/team/types";

type Props = { managesOwners: boolean; defaultValue: Role; locations: Location[]; limitedTo?: string[] | null };

// Every role with what it can do, so nobody has to look that up. Someone who works at the tills can be kept to some locations.
export function RolePicker({ managesOwners, defaultValue, locations, limitedTo }: Props) {
  const [role, setRole] = useState(defaultValue);
  return (
    <div className="grid gap-5">
      <fieldset className="grid gap-2">
        <legend className="mb-2 text-sm font-medium">Role</legend>
        <RadioGroup name="role" value={role} onValueChange={(value) => setRole(value as Role)} className="gap-1.5">
          {assignableRoles(managesOwners).map((one) => (
            <label
              key={one.value}
              className="has-data-[state=checked]:border-primary has-data-[state=checked]:bg-accent/50 hover:bg-accent/40 flex cursor-pointer items-center gap-3 rounded-xl border px-3.5 py-2.5 transition-colors"
            >
              <RadioGroupItem value={one.value} aria-label={one.label} />
              <span className="min-w-0">
                <span className="block text-sm font-medium">{one.label}</span>
                <span className="text-muted-foreground block text-xs">{one.description}</span>
              </span>
            </label>
          ))}
        </RadioGroup>
      </fieldset>
      {worksAtLocations(role) && (locations.length > 0 || limitedTo) && <Where locations={locations} limitedTo={limitedTo ?? null} />}
    </div>
  );
}

function Where({ locations, limitedTo }: { locations: Location[]; limitedTo: string[] | null }) {
  const [where, setWhere] = useState(limitedTo ? "some" : "all");
  return (
    <fieldset className="grid gap-3">
      <legend className="mb-2 text-sm font-medium">Where</legend>
      <RadioGroup name="where" value={where} onValueChange={setWhere}>
        <Label className="flex items-center gap-3 font-normal">
          <RadioGroupItem value="all" /> Every location
        </Label>
        <Label className="flex items-center gap-3 font-normal">
          <RadioGroupItem value="some" /> Only some
        </Label>
      </RadioGroup>
      {where === "some" && (
        <div className="grid gap-3 border-l pl-4">
          {locations.map((location) => (
            <Label key={location.id} className="flex items-center gap-3 font-normal">
              <Checkbox name="location" value={location.id} defaultChecked={limitedTo?.includes(location.id)} className="size-5" />
              <span className="min-w-0 break-words">{location.name}</span>
            </Label>
          ))}
          <p className="text-muted-foreground text-sm">They see only the sales, staff and totals of these.</p>
        </div>
      )}
    </fieldset>
  );
}
