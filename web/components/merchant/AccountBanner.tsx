import { ShieldAlert } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { merchantApi, merchantKey, type Account } from "@/lib/merchant/api";
import { statusLabel } from "@/components/StatusBadge";
import { OnboardingButton } from "./onboarding";

// Shown until the merchant can both take payments and receive payouts.
export async function AccountBanner() {
  if (!(await merchantKey())) return null;
  let account: Account;
  try {
    account = await merchantApi<Account>("/v1/account");
  } catch {
    return null; // The page itself reports API trouble.
  }
  if (account.charges_enabled && account.payouts_enabled) return null;
  const submitted = account.onboarding_status !== "not_submitted";
  const due = account.requirements.currently_due;
  return (
    <Alert variant="warning">
      <ShieldAlert />
      <AlertTitle>
        {account.charges_enabled ? "Payouts are paused until Stripe verifies your account" : "Finish onboarding to take payments"}
      </AlertTitle>
      <AlertDescription className="gap-3">
        <span>
          Status: {statusLabel(account.onboarding_status)}.
          {due.length > 0 && ` Stripe still needs: ${due.map(statusLabel).join(", ").toLowerCase()}.`}
        </span>
        {account.onboarding_status !== "rejected" && (
          <OnboardingButton submitted={submitted} label={submitted ? "Continue onboarding" : "Start onboarding"} />
        )}
      </AlertDescription>
    </Alert>
  );
}
