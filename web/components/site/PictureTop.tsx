import Image from "next/image";
import { AlwaysLight } from "@/components/shell/ThemeProvider";
import { cn } from "@/lib/utils";
import { PAGE } from "./page";

// A photograph across the top of a page, with the words on its empty side, under the page's header (PublicHeader over="band").
// On a phone the words come first and the picture after them, close to what it shows (near). Such a page is always light, as
// its picture is.
// on: what the page writes on the paper and the screens in the photograph. It lies on a sheet that is always exactly as large
// as the whole photograph, however much of it is showing, and --dot on it is one pixel of the photograph (2048 by 1152). It
// multiplies, as ink does: the folds and shadows of the paper show through.
export function PictureTop({
  src,
  alt = "",
  near,
  on,
  className,
  children,
}: {
  src: string;
  alt?: string;
  /** Where a phone stands: --x and --y say which part of the picture is kept, --z how close, --ox and --oy round which point. */
  near?: string;
  on?: React.ReactNode;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="relative isolate">
      <AlwaysLight />
      <div className={cn(PAGE, "pt-22 pb-7 md:min-h-[32.5rem] md:pt-34 md:pb-24", className)}>{children}</div>
      <div className="relative h-60 overflow-clip md:absolute md:inset-0 md:-z-1 md:h-auto">
        {/* Closer is a larger picture and not a scaled one, so that what is written on it stays sharp. */}
        <div
          className={cn(
            "stays-back @container-[size] absolute top-[calc(var(--oy)*(1-var(--z)))] left-[calc(var(--ox)*(1-var(--z)))] size-[calc(100%*var(--z))] [--ox:50%] [--oy:50%] [--x:50%] [--y:50%] [--z:1] md:[--y:45%]",
            near,
          )}
        >
          <Image src={src} alt={alt} fill preload sizes="(min-width: 48rem) 100vw, 220vw" className="object-cover object-[var(--x)_var(--y)]" />
          {on && (
            <div aria-hidden className="@container pointer-events-none absolute top-(--y) left-(--x) aspect-video w-[max(100cqw,177.78cqh)] -translate-x-(--x) -translate-y-(--y) text-[#161a17] mix-blend-multiply select-none">
              <div className="absolute inset-0 [--dot:calc(100cqw/2048)]">{on}</div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
