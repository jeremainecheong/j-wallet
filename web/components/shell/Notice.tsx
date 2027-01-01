import { ArtIcon, type ArtIconName } from "@/components/art-icons";

/** A full-page message. art: the leather object above it; something that broke has none, only the words and a way on. */
export function Notice({ title, art, children, actions }: { title: string; art?: ArtIconName; children: React.ReactNode; actions: React.ReactNode }) {
  return (
    <main className="grid min-h-dvh place-items-center px-6 py-16">
      <div className="max-w-lg text-center">
        {art && <ArtIcon name={art} className="rise-in mx-auto mb-6 size-44 md:size-56" />}
        <h1 className="font-display text-[2.75rem] leading-[1.04] text-balance md:text-6xl">{title}</h1>
        <p className="text-muted-foreground mx-auto mt-5 max-w-sm text-lg text-pretty">{children}</p>
        <div className="mt-9 flex flex-wrap justify-center gap-3">{actions}</div>
      </div>
    </main>
  );
}
