import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Said } from "@/components/help/Said";
import { AnswerForm, CloseButton } from "@/components/ops/AnswerForm";
import { DataError, Loading } from "@/components/ops/parts";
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
    <Suspense fallback={<Loading />}>
      <Question params={params} />
    </Suspense>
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
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <p className="text-muted-foreground tabular text-sm">{one.reference}</p>
          <h1 className={`${styles.pageTitle} break-words`}>{one.name || topicLabel(one.topic)}</h1>
        </div>
        <Badge variant="secondary">{viewOf(one.state).label}</Badge>
      </div>
      <div className="grid items-start gap-6 xl:grid-cols-[1fr_20rem]">
        <section className={styles.section} aria-label="Conversation">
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
          <AnswerForm id={one.id} />
        </section>
        <aside className={styles.section} aria-label="Who is asking">
          <h2 className={styles.sectionTitle}>Who is asking</h2>
          <dl className="space-y-4 text-sm [&_dt]:text-muted-foreground">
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
          {one.state !== "CLOSED" && <CloseButton id={one.id} />}
        </aside>
      </div>
    </>
  );
}
