import { ShopMark } from "@/components/brand/ShopMark";
import { Lockup } from "@/components/shell/Logo";
import { cn } from "@/lib/utils";

export type Words = { title: string; body: string; button: boolean; reward?: boolean };

// The same words on a lock screen, for those who let jwallet show details there.
export function NotificationPreview({ shop, title }: { shop: string; title: string }) {
  return (
    <figure className="bg-accent flex items-center gap-3 rounded-[1.25rem] p-4" data-testid="notification-preview">
      <figcaption className="sr-only">What shows on their phone</figcaption>
      <ShopMark name={shop} className="size-10 text-sm" />
      <div className="min-w-0 text-sm">
        <p className="truncate font-semibold">{shop}</p>
        <p className="text-muted-foreground truncate">{title.trim() || "Your title"}</p>
      </div>
    </figure>
  );
}

// The email as the customer gets it, in the same colours whatever this page's theme is.
export function MessagePreview({ shop, name, title, body, button, reward, className }: Words & { shop: string; name: string | null; className?: string }) {
  const paragraphs = body.trim().split(/\n+/).filter(Boolean);
  return (
    <figure className={cn("rounded-[1.75rem] bg-[#e6ece3] p-4 text-[#161a17] sm:p-5", className)} data-testid="message-preview">
      <figcaption className="sr-only">What your customer gets</figcaption>
      <div className="overflow-hidden rounded-[1.25rem] bg-[#fff]">
        <div className="bg-brand flex h-12 items-center px-6">
          <Lockup className="text-[1rem] text-[#161a17]" />
        </div>
        <div className="grid gap-4 px-6 py-6 text-[0.95rem] leading-relaxed">
          <div>
            <p className="text-sm text-[#59605a]">From {shop}</p>
            <p className={cn("font-display mt-1 text-[1.7rem] leading-[1.02] break-words", !title.trim() && "text-[#59605a]")}>{title.trim() || "Your title"}</p>
          </div>
          {name && <p>Hi {name},</p>}
          {paragraphs.length ? (
            paragraphs.map((paragraph, index) => (
              <p key={index} className="break-words">
                {paragraph}
              </p>
            ))
          ) : (
            <p className="text-[#59605a]">Your message</p>
          )}
          {reward && <p className="rounded-xl bg-[#f7e8ae] px-4 py-3 text-sm">Their own reward goes here, such as $4.50 waiting to spend or 3 of 9 stamps.</p>}
          {button && <span className="mt-1 w-full rounded-full bg-[#455d49] py-3 text-center text-sm font-semibold text-[#fff]">See it</span>}
          <p className="mt-1 text-center text-sm text-[#59605a] underline">Stop messages from {shop}</p>
        </div>
      </div>
    </figure>
  );
}
