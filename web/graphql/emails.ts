// The demo inbox (every email the sandbox sent) and the buyer's email choices.
import type { UserError } from "./auth";

export type DemoEmailSummary = {
  id: string;
  to: string;
  from: string;
  subject: string;
  preview: string;
  sentAt: string;
};
export type DemoEmail = DemoEmailSummary & { html: string };

export const DEMO_INBOX_QUERY = `
  query DemoInbox($to: String) {
    demoInbox(to: $to) { id to from subject preview sentAt }
  }
`;
// null where email is real.
export type DemoInboxData = { demoInbox: DemoEmailSummary[] | null };
export type DemoInboxVariables = { to: string | null };

export const DEMO_EMAIL_QUERY = `
  query DemoEmail($id: ID!) {
    demoEmail(id: $id) { id to from subject preview sentAt html }
  }
`;
export type DemoEmailData = { demoEmail: DemoEmail | null };

export type EmailPreference = { category: string; title: string; description: string; enabled: boolean };

export const EMAIL_PREFERENCES_QUERY = `
  query EmailPreferences {
    viewer { id emailPreferences { category title description enabled } }
  }
`;
export type EmailPreferencesData = { viewer: { id: string; emailPreferences: EmailPreference[] } | null };

export const SET_EMAIL_PREFERENCE_MUTATION = `
  mutation SetEmailPreference($input: SetEmailPreferenceInput!) {
    setEmailPreference(input: $input) {
      emailPreferences { category title description enabled }
      errors { code message }
    }
  }
`;
export type SetEmailPreferenceData = {
  setEmailPreference: { emailPreferences: EmailPreference[] | null; errors: UserError[] };
};
export type SetEmailPreferenceVariables = { input: { category: string; enabled: boolean } };
