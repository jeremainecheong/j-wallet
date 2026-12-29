"use client";

import { useEffect, useState } from "react";
import { toast } from "sonner";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import {
  EMAIL_PREFERENCES_QUERY,
  SET_EMAIL_PREFERENCE_MUTATION,
  type EmailPreference,
  type EmailPreferencesData,
  type SetEmailPreferenceData,
  type SetEmailPreferenceVariables,
} from "@/graphql/emails";
import { graphql } from "@/lib/graphql";

const FAILED = "Could not save that. Try again.";

// Which emails the buyer gets. A switch moves at once and moves back if the
// change could not be saved.
export function EmailPreferences() {
  const [preferences, setPreferences] = useState<EmailPreference[] | "loading" | "failed">("loading");

  useEffect(() => {
    const controller = new AbortController();
    graphql<EmailPreferencesData>(EMAIL_PREFERENCES_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setPreferences(viewer?.emailPreferences ?? []))
      .catch(() => {
        if (!controller.signal.aborted) setPreferences("failed");
      });
    return () => controller.abort();
  }, []);

  function show(category: string, enabled: boolean) {
    setPreferences((now) => (Array.isArray(now) ? now.map((it) => (it.category === category ? { ...it, enabled } : it)) : now));
  }

  async function change(category: string, enabled: boolean) {
    show(category, enabled);
    try {
      const { setEmailPreference } = await graphql<SetEmailPreferenceData, SetEmailPreferenceVariables>(
        SET_EMAIL_PREFERENCE_MUTATION,
        { input: { category, enabled } },
      );
      if (!setEmailPreference.errors.length) return;
      toast.error(setEmailPreference.errors[0].message);
    } catch {
      toast.error(FAILED);
    }
    show(category, !enabled);
  }

  if (preferences === "failed") {
    return <p className="surface text-muted-foreground p-4 text-sm">Your email choices did not load. Reload the page to try again.</p>;
  }
  return (
    <div className="surface divide-y px-4" aria-busy={preferences === "loading"}>
      {preferences === "loading"
        ? [0, 1, 2].map((row) => (
            <div key={row} className="flex items-center justify-between py-4">
              <Skeleton className="h-9 w-48" />
              <Skeleton className="h-7 w-12 rounded-full" />
            </div>
          ))
        : preferences.map(({ category, title, description, enabled }) => (
            <label key={category} className="flex cursor-pointer items-center gap-4 py-3.5">
              <span className="min-w-0 flex-1">
                <span className="block text-sm font-medium">{title}</span>
                <span className="text-muted-foreground block text-sm">{description}</span>
              </span>
              <Switch
                checked={enabled}
                onCheckedChange={(next) => void change(category, next)}
                data-testid={`email-${category}`}
              />
            </label>
          ))}
      <p className="text-muted-foreground py-3.5 text-xs">Sign-in codes and security notices always reach you.</p>
    </div>
  );
}
