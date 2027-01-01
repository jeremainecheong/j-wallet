import { redirect, unstable_rethrow } from "next/navigation";
import { AlertCircle } from "@/components/icons";
import { Afresh } from "@/components/shell/Afresh";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { MerchantApiError } from "@/lib/merchant/api";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { RetryLink } from "./forms";

// Renders a dashboard page for someone who is signed in with a business open,
// and sends everyone else to sign in or set one up. A session that ends
// between two calls lands on sign-in as well.
export async function WithMerchant({ children }: { children: () => Promise<React.ReactNode> }) {
  return <Afresh>{await page(children)}</Afresh>;
}

async function page(children: () => Promise<React.ReactNode>): Promise<React.ReactNode> {
  try {
    // A cashier has the till and nothing else.
    if (!can(await currentTeam(), "business.view")) redirect("/till");
    return await children();
  } catch (error) {
    unstable_rethrow(error);
    if (error instanceof MerchantApiError && error.status === 401) redirect("/sign-in?ended=1");
    return <LoadError error={error} />;
  }
}

export function LoadError({ error }: { error: unknown }) {
  if (!(error instanceof MerchantApiError)) console.error(error);
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>Could not load this page</AlertTitle>
      <AlertDescription className="gap-3">
        {error instanceof MerchantApiError ? error.message : "Unexpected error."}
        <RetryLink />
      </AlertDescription>
    </Alert>
  );
}
