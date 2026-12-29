// Passkeys against edge_api's schema: signing in, unlocking, and the ones a buyer has.
import type { UserError } from "./auth";

export type Passkey = { id: string; name: string; createdAt: string; lastUsedAt: string | null };

const FIELDS = "id name createdAt lastUsedAt";

export const PASSKEYS_QUERY = `
  query Passkeys {
    viewer { id sessionLocks passkeys { ${FIELDS} } }
  }
`;
export type PasskeysData = { viewer: { id: string; sessionLocks: boolean; passkeys: Passkey[] } | null };

type Started = { challengeId: string | null; options: string | null; errors: UserError[] };

export const START_PASSKEY_SIGN_IN_MUTATION = `
  mutation StartPasskeySignIn {
    startPasskeySignIn(input: {}) { challengeId options errors { code message } }
  }
`;
export type StartPasskeySignInData = { startPasskeySignIn: Started };

export const SIGN_IN_WITH_PASSKEY_MUTATION = `
  mutation SignInWithPasskey($input: SignInWithPasskeyInput!) {
    signInWithPasskey(input: $input) { viewer { id email } errors { code message } }
  }
`;
export type SignInWithPasskeyData = {
  signInWithPasskey: { viewer: { id: string; email: string | null } | null; errors: UserError[] };
};

export const START_PASSKEY_SETUP_MUTATION = `
  mutation StartPasskeySetup {
    startPasskeySetup(input: {}) { challengeId options errors { code message } }
  }
`;
export type StartPasskeySetupData = { startPasskeySetup: Started };

export const ADD_PASSKEY_MUTATION = `
  mutation AddPasskey($input: AddPasskeyInput!) {
    addPasskey(input: $input) { passkeys { ${FIELDS} } errors { code message } }
  }
`;
export type AddPasskeyData = { addPasskey: { passkeys: Passkey[] | null; errors: UserError[] } };

export type PasskeyAnswerVariables = { input: { challengeId: string; credential: string } };

export const REMOVE_PASSKEY_MUTATION = `
  mutation RemovePasskey($input: RemovePasskeyInput!) {
    removePasskey(input: $input) { passkeys { ${FIELDS} } errors { code message } }
  }
`;
export type RemovePasskeyData = { removePasskey: { passkeys: Passkey[] | null; errors: UserError[] } };
export type RemovePasskeyVariables = { input: { id: string } };
