import Image from "next/image";
import { Page } from "@/components/motion/Page";
import { Afresh } from "@/components/shell/Afresh";
import { Logo } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { cn } from "@/lib/utils";

const LOOK = { "open-up": "object-[50%_40%]", shopfront: "object-[34%_50%]", "handing-over": "" };

// Signing in, signing up and joining a team. A photograph fills the left half of the window, and the form stands alone on the
// white one. A phone shows only the form, so its button is above the keyboard.
export function AccountPage({ picture, children }: { picture: keyof typeof LOOK; children: React.ReactNode }) {
  return (
    <Page>
      <main className="grid min-h-dvh lg:grid-cols-2">
        <div className="bg-shelf relative max-lg:hidden">
          <Image src={`/art/photos/${picture}.webp`} alt="" fill preload sizes="(min-width: 64rem) 50vw, 1px" className={cn("object-cover", LOOK[picture])} />
        </div>
        <div className="flex min-h-dvh flex-col px-5 py-4 md:px-8 md:py-6">
          <div className="flex items-center justify-between">
            <Logo suffix="Business" className="[&>span:first-child]:text-(--logo)" />
            <SandboxBadge />
          </div>
          <div className="rise-in mx-auto w-full max-w-[25rem] pt-10 pb-12 md:my-auto">
            <Afresh>{children}</Afresh>
          </div>
        </div>
      </main>
    </Page>
  );
}

/** The one question of such a page, and what it is for. */
export function Asking({ title, children }: { title: React.ReactNode; children?: React.ReactNode }) {
  return (
    <div className="mb-8">
      <h1 className="font-display text-[2.35rem] leading-[0.92] text-balance break-words md:text-[2.75rem]">{title}</h1>
      {children && <p className="text-muted-foreground mt-3.5 text-pretty">{children}</p>}
    </div>
  );
}
