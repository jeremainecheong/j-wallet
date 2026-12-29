// Downloading the buyer's data and deleting their account. Both are confirmed with a code from their inbox.
import type { UserError } from "./auth";

export type PersonalData = { deleteAt: string | null; blockers: string[] };

export const PERSONAL_DATA_QUERY = `
  query PersonalData {
    viewer { id email personalData { deleteAt blockers } }
  }
`;
export type PersonalDataQuery = { viewer: { id: string; email: string | null; personalData: PersonalData | null } | null };

export type PersonalDataAction = "DOWNLOAD" | "DELETE";

export const START_PERSONAL_DATA_ACTION = `
  mutation StartPersonalDataAction($input: StartPersonalDataActionInput!) {
    startPersonalDataAction(input: $input) { confirmationId devCode errors { code message } }
  }
`;
export type StartPersonalDataAction = {
  startPersonalDataAction: { confirmationId: string | null; devCode: string | null; errors: UserError[] };
};

export type Confirmation = { input: { confirmationId: string; code: string } };

export const DOWNLOAD_PERSONAL_DATA = `
  mutation DownloadPersonalData($input: DownloadPersonalDataInput!) {
    downloadPersonalData(input: $input) { file errors { code message } }
  }
`;
export type DownloadPersonalData = { downloadPersonalData: { file: string | null; errors: UserError[] } };

export const SCHEDULE_ACCOUNT_DELETION = `
  mutation ScheduleAccountDeletion($input: ScheduleAccountDeletionInput!) {
    scheduleAccountDeletion(input: $input) { personalData { deleteAt blockers } errors { code message } }
  }
`;
export type ScheduleAccountDeletion = { scheduleAccountDeletion: { personalData: PersonalData | null; errors: UserError[] } };

export const CANCEL_ACCOUNT_DELETION = `
  mutation CancelAccountDeletion {
    cancelAccountDeletion(input: {}) { personalData { deleteAt blockers } errors { code message } }
  }
`;
export type CancelAccountDeletion = { cancelAccountDeletion: { personalData: PersonalData | null; errors: UserError[] } };
