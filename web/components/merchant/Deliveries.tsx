import Link from "next/link";
import { ResendButton } from "@/components/merchant/webhooks";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import type { WebhookDelivery } from "@/lib/merchant/api";
import { deliveryStatus } from "@/lib/merchant/words";

// What was sent to one endpoint, newest first. The event's name opens everything known about it.
export function Deliveries({ deliveries }: { deliveries: WebhookDelivery[] }) {
  return (
    <Table>
      <TableHeader>
        <TableRow>
          <TableHead className="pl-6">Event</TableHead>
          <TableHead>Status</TableHead>
          <TableHead className="hidden md:table-cell">Tries</TableHead>
          <TableHead className="hidden md:table-cell">Last answer</TableHead>
          <TableHead className="hidden lg:table-cell">When</TableHead>
          <TableHead className="w-12">
            <span className="sr-only">Send again</span>
          </TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {deliveries.map((delivery) => (
          <TableRow key={delivery.event}>
            <TableCell className="py-3 pl-6 max-md:w-full max-md:max-w-0">
              <div className="flex items-center gap-2">
                <Link
                  href={`/dashboard/webhooks/${delivery.webhook_endpoint}/${delivery.event}`}
                  className="focus-visible:ring-ring/60 truncate rounded font-mono text-xs font-medium underline-offset-4 outline-none hover:underline focus-visible:ring-[3px]"
                >
                  {delivery.event_type}
                </Link>
                {delivery.test_event && <Badge variant="outline">Test</Badge>}
              </div>
              <div className="text-muted-foreground mt-1 truncate text-xs lg:hidden">
                <Time at={delivery.created} />
              </div>
            </TableCell>
            <TableCell>
              <StatusBadge status={delivery.status} label={deliveryStatus(delivery.status)} />
            </TableCell>
            <TableCell className="tabular hidden md:table-cell">{delivery.attempts}</TableCell>
            <TableCell className="text-muted-foreground hidden max-w-56 truncate md:table-cell">
              {delivery.last_response_status ?? (delivery.last_error ? "No answer" : "")}
            </TableCell>
            <TableCell className="text-muted-foreground hidden lg:table-cell">
              <Time at={delivery.created} />
            </TableCell>
            <TableCell>
              <Can permission="developers.manage">
                <ResendButton endpointId={delivery.webhook_endpoint} eventId={delivery.event} />
              </Can>
            </TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
}
