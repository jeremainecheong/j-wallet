// The clean-up of old data, and deleted accounts (ruby/edge_api/app/controllers/ops_personal_data_controller.rb).
export type CleanupRule = {
  key: string;
  what: string;
  keep: string;
  ran_at: string | null;
  removed: number;
  removed_total: number;
};
export type Cleanup = { rules: CleanupRule[]; scheduled: number; held: number; deleted: number; may_look_up: boolean };
export type DeletedAccount = {
  email: string;
  first_name: string;
  last_name: string;
  country: string;
  verified: string;
  opened_at: string;
};
