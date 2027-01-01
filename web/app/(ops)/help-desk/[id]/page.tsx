import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Said } from "@/components/help/Said";
import { AnswerForm, CloseButton } from "@/components/ops/AnswerForm";
import { Back, DataError, FactsAndDecision, Loading, OpsHead } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { Badge } from "@/components/ui/badge";
import { topicLabel } from "@/lib/help/topics";
import { OpsRefusal, opsRest } from "@/lib/ops/client";
import { customerPath, KIND_LABEL } from "@/lib/ops/customers";
import { isUuid } from "@/lib/ops/format";
import { type StaffConversation, viewOf } from "@/lib/ops/help";

export const metadata: Metadata = { title: "Question" };

type Props = { params: Promise<{ id: string }> };

export default function QuestionPage({ params }: Props) {
  return (
    <>
      <Back href="/help-desk">Questions</Back>
      <Suspense fallback={<Loading />}>
        <Question params={params} />
      </Suspense>
    </>
  );
}

async function Question({ params }: Props) {
  const { id } = await params;
  if (!isUuid(id)) notFound();
  let one: StaffConversation;
  try {
    one = await opsRest<StaffConversation>(`/ops/help/${id}`);
  } catch (error) {
    if (error instanceof OpsRefusal && error.status === 404) notFound();
    return <DataError error={error} />;
  }
  return (
    <>
      <OpsHead title={one.name || topicLabel(one.topic)}>
        <span className="flex flex-wrap items-center gap-x-3 gap-y-1">
          <Badge variant={one.state === "OPEN" ? "warning" : "secondary"}>{viewOf(one.state).label}</Badge>
          <span className="tabular">{one.reference}</span>
        </span>
      </OpsHead>
      <FactsAndDecision
        label="Your answer"
        decision={
          <>
            <h2 className={styles.sectionTitle}>Your answer</h2>
            <AnswerForm id={one.id} />
            {one.state !== "CLOSED" && <CloseButton id={one.id} />}
          </>
        }
        first={
          <section className="border-t pt-7" aria-label="Conversation">
            <ol className="space-y-4">
              {one.messages.map((message) => (
                <Said
                  key={message.id}
                  who={message.author === "STAFF" ? `${message.staff_name}${message.internal ? ", note for staff" : ""}` : one.name || "Customer"}
                  at={message.at}
                  mine={message.author === "STAFF"}
                  note={message.internal}
                >
                  {message.body}
                </Said>
              ))}
            </ol>
          </section>
        }
      >
        <section className={styles.section} aria-label="Who is asking">
          <h2 className={styles.sectionTitle}>Who is asking</h2>
          <dl className="grid gap-x-10 gap-y-5 text-sm sm:grid-cols-2 [&_dt]:text-muted-foreground">
            <div>
              <dt>Address they gave</dt>
              <dd className="break-all">{one.email}</dd>
              <dd className="text-muted-foreground mt-1 text-pretty">
                {one.address_confirmed
                  ? "They opened the link we sent there, so it is theirs."
                  : "They have not opened our link yet. Anyone can type any address, so do not tell them anything about an account."}
              </dd>
            </div>
            <div>
              <dt>About</dt>
              <dd>{topicLabel(one.topic)}</dd>
            </div>
            <div>
              <dt>Customers with this address</dt>
              {one.customers.length === 0 && <dd>None</dd>}
              {one.customers.map((customer) => (
                <dd key={customer.id}>
                  <Link href={customerPath(customer.kind, customer.id)} className="font-medium underline underline-offset-4">
                    {customer.name || "No name yet"}
                  </Link>
                  , {KIND_LABEL[customer.kind].toLowerCase()}
                </dd>
              ))}
            </div>
          </dl>
        </section>
      </FactsAndDecision>
    </>
  );
}
