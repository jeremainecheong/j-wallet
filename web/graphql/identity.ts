// Buyer KYC against edge_api's schema (ruby/edge_api/schema.graphql): the
// buyer's tier, the wallet limits it gives, and the steps to raise it.
import type { UserError } from "./checkout";

export type BuyerTier = "UNVERIFIED" | "BASIC" | "VERIFIED";
export type IdentityNextAction = "SUBMIT_PROFILE" | "VERIFY_IDENTITY" | "WAIT" | "NONE";
export type IdentityCheckStatus = "PENDING" | "PROCESSING" | "REQUIRES_INPUT" | "VERIFIED" | "CANCELED";

// Minor units as GraphQL BigInt strings; null means no limit.
export type WalletLimits = {
  maxBalanceMinor: string | null;
  topupWindowMinor: string | null;
  sendWindowMinor: string | null;
  maxSendMinor: string;
  windowDays: number;
};

export type BuyerIdentity = {
  tier: BuyerTier;
  nextAction: IdentityNextAction;
  restrictedProducts: string[];
  limits: WalletLimits;
  profile: { firstName: string; lastName: string; country: string } | null;
  verification: {
    id: string;
    status: IdentityCheckStatus;
    lastErrorCode: string | null;
    current: boolean;
  } | null;
};

const IDENTITY_FIELDS = `
  tier
  nextAction
  restrictedProducts
  limits { maxBalanceMinor topupWindowMinor sendWindowMinor maxSendMinor windowDays }
  profile { firstName lastName country }
  verification { id status lastErrorCode current }
`;

export const IDENTITY_QUERY = `
  query BuyerIdentity {
    viewer { id identity { ${IDENTITY_FIELDS} } }
  }
`;

export type IdentityData = {
  viewer: { id: string; identity: BuyerIdentity } | null;
};

export const SUBMIT_BUYER_PROFILE_MUTATION = `
  mutation SubmitBuyerProfile($input: SubmitBuyerProfileInput!) {
    submitBuyerProfile(input: $input) { identity { ${IDENTITY_FIELDS} } errors { code message } }
  }
`;

export type SubmitBuyerProfileVariables = {
  input: {
    firstName: string;
    lastName: string;
    country: string;
    idempotencyKey: string;
  };
};
export type SubmitBuyerProfileData = {
  submitBuyerProfile: { identity: BuyerIdentity | null; errors: UserError[] };
};

export const VERIFY_IDENTITY_FOR_TEST_MUTATION = `
  mutation VerifyIdentityForTest($input: VerifyIdentityForTestInput!) {
    verifyIdentityForTest(input: $input) { identity { ${IDENTITY_FIELDS} } errors { code message } }
  }
`;

export type VerifyIdentityForTestData = {
  verifyIdentityForTest: {
    identity: BuyerIdentity | null;
    errors: UserError[];
  };
};

export const START_IDENTITY_VERIFICATION_MUTATION = `
  mutation StartIdentityVerification($input: StartIdentityVerificationInput!) {
    startIdentityVerification(input: $input) { url identity { ${IDENTITY_FIELDS} } errors { code message } }
  }
`;

export type StartIdentityVerificationData = {
  startIdentityVerification: { url: string | null; identity: BuyerIdentity | null; errors: UserError[] };
};
