// Email + one-time-code sign-in (edge_api startSignIn / verifySignIn).
export const START_SIGN_IN_MUTATION = `
  mutation StartSignIn($input: StartSignInInput!) {
    startSignIn(input: $input) {
      signInId
      expiresAt
      devCode
      errors { code message }
    }
  }
`;

export type UserError = { code: string; message: string };

export type StartSignInData = {
  startSignIn: {
    signInId: string | null;
    expiresAt: string | null;
    devCode: string | null;
    errors: UserError[];
  };
};
export type StartSignInVariables = { input: { email: string } };

export const VERIFY_SIGN_IN_MUTATION = `
  mutation VerifySignIn($input: VerifySignInInput!) {
    verifySignIn(input: $input) {
      token
      created
      viewer { id email }
      errors { code message }
    }
  }
`;

export type VerifySignInData = {
  verifySignIn: {
    token: string | null;
    created: boolean;
    viewer: { id: string; email: string | null } | null;
    errors: UserError[];
  };
};
export type VerifySignInVariables = {
  input: { signInId: string; code: string };
};

// Ends every session this buyer has, this one included: drop the token afterwards.
export const SIGN_OUT_EVERYWHERE_MUTATION = `
  mutation SignOutEverywhere {
    signOutEverywhere(input: {}) { signedOut errors { code message } }
  }
`;

export type SignOutEverywhereData = { signOutEverywhere: { signedOut: boolean; errors: UserError[] } };
