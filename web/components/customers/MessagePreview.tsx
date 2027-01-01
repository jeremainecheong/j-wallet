import { ShopMark } from "@/components/brand/ShopMark";
import { cn } from "@/lib/utils";

export type Words = { title: string; body: string; button: boolean; reward?: boolean };

// The same words on a lock screen, for those who let jwallet show details there.
export function NotificationPreview({ shop, title }: { shop: string; title: string }) {
  return (
    <figure className="surface flex items-center gap-3 p-4" data-testid="notification-preview">
      <figcaption className="sr-only">What shows on their phone</figcaption>
      <ShopMark name={shop} className="size-9 text-sm" />
      <div className="min-w-0 text-sm">
        <p className="truncate font-medium">{shop}</p>
        <p className="text-muted-foreground truncate">{title.trim() || "Your title"}</p>
      </div>
    </figure>
  );
}

// The email as the customer gets it. White in both themes, like the email.
export function MessagePreview({ shop, name, title, body, button, reward, className }: Words & { shop: string; name: string | null; className?: string }) {
  const paragraphs = body.trim().split(/\n+/).filter(Boolean);
  return (
    <figure className={cn("overflow-hidden rounded-[1.75rem] border bg-white text-neutral-900 shadow-sm", className)} data-testid="message-preview">
      <figcaption className="sr-only">What your customer gets</figcaption>
      <div className="bg-brand text-vault-foreground px-6 py-7">
        <div className="flex items-center gap-3">
          <ShopMark name={shop} className="size-9" />
          <p className="text-vault-muted text-sm">From {shop}</p>
        </div>
        <p className={cn("font-display mt-5 text-2xl leading-tight break-words", !title.trim() && "opacity-40")}>{title.trim() || "Your title"}</p>
      </div>
      <div className="grid gap-4 px-6 py-6 text-[0.95rem] leading-relaxed">
        {name && <p>Hi {name},</p>}
        {paragraphs.length ? (
          paragraphs.map((paragraph, index) => (
            <p key={index} className="break-words">
              {paragraph}
            </p>
          ))
        ) : (
          <p className="text-neutral-500">Your message</p>
        )}
        {reward && <p className="rounded-2xl border border-dashed border-neutral-300 px-4 py-3 text-sm text-neutral-600">Their own reward goes here, such as $4.50 waiting to spend or 3 of 9 stamps.</p>}
        {button && <span className="mt-1 w-full rounded-full bg-[#455d49] py-3 text-center text-sm font-semibold text-white">See it</span>}
        <p className="mt-2 text-center text-sm text-neutral-500 underline">Stop messages from {shop}</p>
      </div>
    </figure>
  );
}
