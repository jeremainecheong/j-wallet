import { redirect, unstable_rethrow } from "next/navigation";
import { AlertCircle } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { MerchantApiError } from "@/lib/merchant/api";
import { currentTeam } from "@/lib/team/api";
import { RetryLink } from "./forms";

// Renders a dashboard page for someone who is signed in with a business open,
// and sends everyone else to sign in or set one up. A session that ends
// between two calls lands on sign-in as well.
export async function WithMerchant({ children }: { children: () => Promise<React.ReactNode> }) {
  try {
    await currentTeam();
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
