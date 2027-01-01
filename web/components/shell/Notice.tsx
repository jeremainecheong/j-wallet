import { ArtIcon, type ArtIconName } from "@/components/art-icons";
import { cn } from "@/lib/utils";

/**
 * A full-page message. art: the leather object above it, or picture for one of its own; something that broke has none, only the
 * words and a way on. On a phone held sideways the words stand beside the picture, or they would be below the edge.
 */
export function Notice({ title, art, picture, children, actions }: { title: string; art?: ArtIconName; picture?: React.ReactNode; children: React.ReactNode; actions: React.ReactNode }) {
  return (
    <main className="grid min-h-dvh grid-cols-1 place-items-center px-6 py-16 sideways:py-8">
      <div className={cn("max-w-lg text-center", picture && "sideways:flex sideways:max-w-full sideways:items-center sideways:gap-10 sideways:text-left")}>
        {picture}
        {art && <ArtIcon name={art} className="rise-in mx-auto mb-6 size-44 md:size-56" />}
        <div className={cn(picture && "sideways:w-96 sideways:min-w-0")}>
          <h1 className="font-display text-[2.75rem] leading-[0.94] text-balance md:text-6xl sideways:text-[2.5rem]">{title}</h1>
          <p className="text-muted-foreground mx-auto mt-5 max-w-sm text-lg text-pretty">{children}</p>
          <div className={cn("mt-9 flex flex-wrap justify-center gap-3 sideways:mt-7", picture && "sideways:justify-start")}>{actions}</div>
        </div>
      </div>
    </main>
  );
}
