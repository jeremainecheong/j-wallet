import { signOutOperator } from "@/app/ops/actions";
import { LogOut } from "@/components/icons";
import { DataError } from "@/components/ops/parts";
import { LeaveForm, SubmitButton } from "@/components/SubmitButton";
import { OpsSignInRequired, opsQuery } from "@/lib/ops/client";
import { humanize } from "@/lib/ops/format";
import { CURRENT_OPERATOR, type Operator } from "@/lib/ops/queries";

// Who is signed in. Without a live session it redirects to sign-in, which
// covers pages that show nothing until something is searched.
export async function OperatorIdentity() {
  let operator: Operator;
  try {
    operator = (await opsQuery<{ operator: Operator }>(CURRENT_OPERATOR)).operator;
  } catch (error) {
    if (error instanceof OpsSignInRequired) return <DataError error={error} />;
    return null; // the page itself reports that the API is down
  }
  return (
    <div className="min-w-0 text-sm" title={operator.email}>
      <p className="truncate font-medium">{operator.name}</p>
      <p className="text-muted-foreground truncate text-xs">{humanize(operator.role)}</p>
    </div>
  );
}

export function OperatorMenu() {
  return (
    <LeaveForm action={signOutOperator}>
      <SubmitButton variant="ghost" size="icon" aria-label="Sign out" title="Sign out" icon={<LogOut />} />
    </LeaveForm>
  );
}
