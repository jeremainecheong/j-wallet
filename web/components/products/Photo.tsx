import { cn } from "@/lib/utils";

type Props = { id: string; alt?: string; className?: string; /** On the screen when the page opens. */ eager?: boolean; /** The largest thing on the page: it is fetched before anything else. */ first?: boolean };

// Already small when it was sent (lib/products/photo), so it is shown as it is.
export function Photo({ id, alt = "", className, eager = false, first = false }: Props) {
  // eslint-disable-next-line @next/next/no-img-element
  return <img src={`/photos/${id}`} alt={alt} loading={eager || first ? "eager" : "lazy"} fetchPriority={first ? "high" : undefined} decoding="async" className={cn("bg-muted object-cover", className)} />;
}
