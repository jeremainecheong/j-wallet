"use client";

import Link from "next/link";
import { saveBooks } from "@/app/(merchant)/dashboard/reports/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { ACCOUNTS, PROGRAMS } from "@/lib/reports/books";
import type { Books, Program } from "@/lib/reports/types";
import { cn } from "@/lib/utils";

// Which program, by address, so its own usual names can fill the form.
export function Programs({ program, hrefs }: { program: Program; hrefs: Record<Program, string> }) {
  return (
    <div role="group" aria-label="Bookkeeping program" className="bg-foreground/5 flex w-fit gap-1 rounded-full p-1">
      {(Object.keys(PROGRAMS) as Program[]).map((id) => (
        <Link
          key={id}
          href={hrefs[id]}
          scroll={false}
          aria-current={id === program ? "true" : undefined}
          className={cn(
            "focus-visible:ring-ring/50 text-muted-foreground hover:text-foreground rounded-full px-4 py-1.5 text-sm font-medium outline-none focus-visible:ring-[3px]",
            id === program && "bg-card text-foreground shadow-xs",
          )}
        >
          {PROGRAMS[id]}
        </Link>
      ))}
    </div>
  );
}

export function BooksForm({ books, mayEdit, needed }: { books: Books; mayEdit: boolean; needed: string[] }) {
  const [state, action, pending] = useToastAction(saveBooks, "Accounts saved");
  const xero = books.program === "xero";
  return (
    <Card id="accounts" className="scroll-mt-6">
      <CardHeader>
        <CardTitle>Your accounts in {PROGRAMS[books.program]}</CardTitle>
        <CardDescription>
          {xero ? "The code of each account, from your chart of accounts." : "The name of each account, spelled as in your chart of accounts. An account inside another is written Parent:Account."} {!books.saved && "We filled in the usual ones. Check them once."}
        </CardDescription>
      </CardHeader>
      <Form action={action} className="contents">
        <CardContent>
          <input type="hidden" name="program" value={books.program} />
          <fieldset disabled={!mayEdit} className="grid gap-x-8 gap-y-5 sm:grid-cols-2">
            {ACCOUNTS.map(([key, label, hint]) => (
              <div key={key} className="grid content-start gap-1.5">
                <Label htmlFor={`account-${key}`}>{label}</Label>
                <Input id={`account-${key}`} name={key} defaultValue={books.accounts[key]} maxLength={100} autoComplete="off" placeholder={needed.includes(label) ? "Needed for this month" : undefined} aria-describedby={`account-${key}-hint`} />
                <p id={`account-${key}-hint`} className="text-muted-foreground text-xs">
                  {hint}
                </p>
              </div>
            ))}
            {xero && (
              <div className="grid content-start gap-1.5">
                <Label htmlFor="account-untaxed">Tax rate for these entries</Label>
                <Input id="account-untaxed" name="untaxed" defaultValue={books.untaxed} maxLength={100} autoComplete="off" aria-describedby="account-untaxed-hint" />
                <p id="account-untaxed-hint" className="text-muted-foreground text-xs">
                  The name Xero uses for no tax. Sales tax has its own line, so nothing is taxed twice.
                </p>
              </div>
            )}
          </fieldset>
        </CardContent>
        <CardFooter className="flex-wrap gap-4 border-t pt-6">
          {mayEdit ? (
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Save accounts
            </Button>
          ) : (
            <p className="text-muted-foreground text-sm">Owners and admins can change these.</p>
          )}
          <FormError state={state} />
        </CardFooter>
      </Form>
    </Card>
  );
}
