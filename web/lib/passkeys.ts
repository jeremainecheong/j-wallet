import {
  ADD_PASSKEY_MUTATION,
  SIGN_IN_WITH_PASSKEY_MUTATION,
  START_PASSKEY_SETUP_MUTATION,
  START_PASSKEY_SIGN_IN_MUTATION,
  type AddPasskeyData,
  type Passkey,
  type PasskeyAnswerVariables,
  type SignInWithPasskeyData,
  type StartPasskeySetupData,
  type StartPasskeySignInData,
} from "@/graphql/passkeys";
import { forgetBalance } from "./app/lastBalance";
import { markSignedIn, rememberEmail } from "./buyerSession";
import { graphql } from "./graphql";

// The browser's passkey API works in bytes and our server in JSON, where bytes are base64url text. Browsers learned to
// translate by themselves only recently, so we do it.
export function toBytes(text: string): Uint8Array<ArrayBuffer> {
  return Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
}

export function toText(bytes: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

type Named = { id: string; type: "public-key"; transports?: AuthenticatorTransport[] };
const named = (list: Named[] = []) => list.map((it) => ({ ...it, id: toBytes(it.id) }));

function answerJson(credential: PublicKeyCredential): string {
  const { response } = credential;
  const fields =
    response instanceof AuthenticatorAttestationResponse
      ? { attestationObject: toText(response.attestationObject), transports: response.getTransports?.() ?? [] }
      : {
          authenticatorData: toText((response as AuthenticatorAssertionResponse).authenticatorData),
          signature: toText((response as AuthenticatorAssertionResponse).signature),
          userHandle: (response as AuthenticatorAssertionResponse).userHandle && toText((response as AuthenticatorAssertionResponse).userHandle!),
        };
  return JSON.stringify({
    id: credential.id,
    rawId: toText(credential.rawId),
    type: credential.type,
    authenticatorAttachment: credential.authenticatorAttachment,
    clientExtensionResults: {},
    response: { clientDataJSON: toText(response.clientDataJSON), ...fields },
  });
}

// Whether this browser can use passkeys here. They belong to a web address with a name, so not one of numbers.
export function passkeysWork(): boolean {
  return typeof window.PublicKeyCredential === "function" && window.isSecureContext && !/^[\d.]+$|:/.test(window.location.hostname);
}

// done: it worked. dismissed: the person closed their device's question, or took too long. have: this device already
// holds a passkey for the account.
export type Outcome = { kind: "done"; passkeys?: Passkey[] } | { kind: "dismissed" } | { kind: "have" } | { kind: "refused"; message: string };

const TROUBLE = "That did not work on this device. Try again, or use an emailed code.";

function dismissed(error: unknown): Outcome {
  const name = error instanceof DOMException ? error.name : "";
  if (name === "NotAllowedError" || name === "AbortError") return { kind: "dismissed" };
  if (name === "InvalidStateError") return { kind: "have" };
  return { kind: "refused", message: TROUBLE };
}

// Signs in, or opens the locked wallet again. The device asks for the face, finger or screen lock.
export async function signInWithPasskey(): Promise<Outcome> {
  const { startPasskeySignIn: started } = await graphql<StartPasskeySignInData>(START_PASSKEY_SIGN_IN_MUTATION);
  if (!started.challengeId || !started.options) return { kind: "refused", message: started.errors[0]?.message ?? TROUBLE };
  const options = JSON.parse(started.options);
  let made: Credential | null;
  try {
    made = await navigator.credentials.get({
      publicKey: { ...options, extensions: undefined, challenge: toBytes(options.challenge), allowCredentials: named(options.allowCredentials) },
    });
  } catch (error) {
    return dismissed(error);
  }
  if (!made) return { kind: "dismissed" };
  const input = { challengeId: started.challengeId, credential: answerJson(made as PublicKeyCredential) };
  const { signInWithPasskey: result } = await graphql<SignInWithPasskeyData, PasskeyAnswerVariables>(SIGN_IN_WITH_PASSKEY_MUTATION, { input });
  if (!result.viewer) return { kind: "refused", message: result.errors[0]?.message ?? TROUBLE };
  if (result.viewer.email) rememberEmail(result.viewer.email);
  return { kind: "done" };
}

// Makes a passkey on this device. From then on the wallet locks itself here, so the last balance is no longer kept.
export async function addPasskey(): Promise<Outcome> {
  const { startPasskeySetup: started } = await graphql<StartPasskeySetupData>(START_PASSKEY_SETUP_MUTATION);
  if (!started.challengeId || !started.options) return { kind: "refused", message: started.errors[0]?.message ?? TROUBLE };
  const options = JSON.parse(started.options);
  let made: Credential | null;
  try {
    made = await navigator.credentials.create({
      publicKey: {
        ...options,
        extensions: undefined,
        challenge: toBytes(options.challenge),
        user: { ...options.user, id: toBytes(options.user.id) },
        excludeCredentials: named(options.excludeCredentials),
      },
    });
  } catch (error) {
    return dismissed(error);
  }
  if (!made) return { kind: "dismissed" };
  const input = { challengeId: started.challengeId, credential: answerJson(made as PublicKeyCredential) };
  const { addPasskey: result } = await graphql<AddPasskeyData, PasskeyAnswerVariables>(ADD_PASSKEY_MUTATION, { input });
  if (!result.passkeys) return { kind: "refused", message: result.errors[0]?.message ?? TROUBLE };
  startLocking();
  return { kind: "done", passkeys: result.passkeys };
}

// Turns the lock on for this device: with a new passkey, or with one that is already on it.
export async function turnOnLock(): Promise<Outcome> {
  const made = await addPasskey();
  if (made.kind !== "have") return made;
  const used = await signInWithPasskey();
  if (used.kind === "done") startLocking();
  return used;
}

function startLocking() {
  forgetBalance();
  // The session is a new one, so answers asked for with the old one no longer count.
  markSignedIn({ locks: true });
}
