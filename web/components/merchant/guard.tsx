import { AlertCircle } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { MerchantApiError, merchantKey } from "@/lib/merchant/api";
import { MerchantSignIn, RetryLink } from "./forms";

// Renders the sign-in card when there is no key, and the page otherwise. A
// 401 from the API (revoked key) also lands on sign-in.
export async function WithMerchant({ children }: { children: () => Promise<React.ReactNode> }) {
  if (!(await merchantKey())) return <MerchantSignIn />;
  try {
    return await children();
  } catch (error) {
    if (error instanceof MerchantApiError && error.status === 401) return <MerchantSignIn />;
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
