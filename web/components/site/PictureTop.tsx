import Image from "next/image";
import { AlwaysLight } from "@/components/shell/ThemeProvider";
import { cn } from "@/lib/utils";
import { PAGE } from "./page";

// A photograph across the top of a page, with the words on its empty side, under the page's header (PublicHeader over="band").
// On a phone the words come first and the picture after them, close to what it shows (near). Such a page is always light, as
// its picture is.
export function PictureTop({ src, alt = "", near, className, children }: { src: string; alt?: string; near?: string; className?: string; children: React.ReactNode }) {
  return (
    <div className="relative isolate">
      <AlwaysLight />
      <div className={cn(PAGE, "pt-22 pb-7 md:min-h-[32.5rem] md:pt-34 md:pb-24", className)}>{children}</div>
      <div className="relative h-60 overflow-clip md:absolute md:inset-0 md:-z-1 md:h-auto">
        <Image src={src} alt={alt} fill preload sizes="(min-width: 48rem) 100vw, 220vw" className={cn("stays-back object-cover md:object-[50%_45%]", near)} />
      </div>
    </div>
  );
}
