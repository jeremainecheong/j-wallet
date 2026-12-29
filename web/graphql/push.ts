// Notifications on the buyer's own device.
import type { UserError } from "./auth";

export type PushPreference = { category: string; title: string; description: string; enabled: boolean };
const FIELDS = `publicKey on showDetails preferences { category title description enabled }`;
export type PushFields = { publicKey: string; on: boolean; showDetails: boolean; preferences: PushPreference[] };

export const PUSH_QUERY = `
  query Push($endpoint: String) {
    viewer { id push(endpoint: $endpoint) { ${FIELDS} } }
  }
`;
export type PushData = { viewer: { id: string; push: PushFields | null } | null };
export type PushVariables = { endpoint: string | null };

export const TURN_ON_PUSH_MUTATION = `
  mutation TurnOnPush($input: TurnOnPushInput!) {
    turnOnPush(input: $input) { push { ${FIELDS} } errors { code message } }
  }
`;
export const SET_PUSH_PREFERENCE_MUTATION = `
  mutation SetPushPreference($input: SetPushPreferenceInput!) {
    setPushPreference(input: $input) { push { ${FIELDS} } errors { code message } }
  }
`;
export type PushChange = { push: PushFields | null; errors: UserError[] };

export const TURN_OFF_PUSH_MUTATION = `
  mutation TurnOffPush($input: TurnOffPushInput!) {
    turnOffPush(input: $input) { turnedOff errors { code message } }
  }
`;
export type TurnOffPushData = { turnOffPush: { turnedOff: boolean; errors: UserError[] } };
