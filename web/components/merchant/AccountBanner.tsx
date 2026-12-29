import { ShieldAlert } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { merchantApi, type Account } from "@/lib/merchant/api";
import { neededInWords } from "@/lib/merchant/requirements";
import { currentTeamOrNull } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { OnboardingButton, RefreshWhileChecking } from "./onboarding";

// Shown until the merchant can both take payments and receive payouts.
export async function AccountBanner() {
  const team = await currentTeamOrNull();
  if (!team) return null;
  let account: Account;
  try {
    account = await merchantApi<Account>("/v1/account");
  } catch {
    return null; // The page itself reports API trouble.
  }
  if (account.charges_enabled && account.payouts_enabled) return null;
  const submitted = account.onboarding_status !== "not_submitted";
  const needed = neededInWords(account.requirements.currently_due);
  return (
    <Alert variant={account.charges_enabled ? "default" : "warning"}>
      <ShieldAlert />
      <AlertTitle>
        {account.charges_enabled ? "One step left before payouts reach your bank" : "Payments are paused on your account"}
      </AlertTitle>
      <AlertDescription className="gap-3">
        <span>
          {account.onboarding_status === "rejected"
            ? "Your application was not approved."
            : needed
              ? `Still needed: ${needed}.`
              : submitted
                ? "We are checking your details. This usually takes a moment."
                : "You can take test payments now. Tell us where to send your money when you are ready."}
        </span>
        {!can(team, "account.manage") && <span>An owner or admin can finish this.</span>}
        {account.onboarding_status !== "rejected" && can(team, "account.manage") && (
          <OnboardingButton submitted={submitted} label={submitted ? "Carry on" : "Set up payouts"} />
        )}
        {submitted && account.onboarding_status !== "rejected" && <RefreshWhileChecking />}
      </AlertDescription>
    </Alert>
  );
}
