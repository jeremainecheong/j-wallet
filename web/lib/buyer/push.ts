import {
  PUSH_QUERY,
  SET_PUSH_PREFERENCE_MUTATION,
  TURN_OFF_PUSH_MUTATION,
  TURN_ON_PUSH_MUTATION,
  type PushChange,
  type PushData,
  type PushFields,
  type PushVariables,
  type TurnOffPushData,
} from "@/graphql/push";
import type { PushApi, PushSettings } from "@/lib/app/push";
import { graphql } from "@/lib/graphql";

const settings = (push: PushFields | null): PushSettings =>
  push ? { key: push.publicKey, on: push.on, showDetails: push.showDetails, preferences: push.preferences } : { key: null, on: false, showDetails: false, preferences: [] };

function changed({ push, errors }: PushChange): PushSettings {
  if (errors.length || !push) throw new Error(errors[0]?.message ?? "Could not save that. Try again.");
  return settings(push);
}

// Notifications for the signed-in buyer.
export const buyerPush: PushApi = {
  audience: "buyer",
  status: async (endpoint) => settings((await graphql<PushData, PushVariables>(PUSH_QUERY, { endpoint })).viewer?.push ?? null),
  turnOn: async (input) => changed((await graphql<{ turnOnPush: PushChange }, { input: typeof input }>(TURN_ON_PUSH_MUTATION, { input })).turnOnPush),
  choose: async (category, enabled, endpoint) => {
    const variables = { input: { category, enabled, endpoint } };
    return changed((await graphql<{ setPushPreference: PushChange }, typeof variables>(SET_PUSH_PREFERENCE_MUTATION, variables)).setPushPreference);
  },
  turnOff: async (endpoint) => {
    const variables = { input: { endpoint } };
    const { turnOffPush } = await graphql<TurnOffPushData, typeof variables>(TURN_OFF_PUSH_MUTATION, variables);
    if (!turnOffPush.turnedOff) throw new Error(turnOffPush.errors[0]?.message ?? "Could not save that. Try again.");
  },
};
