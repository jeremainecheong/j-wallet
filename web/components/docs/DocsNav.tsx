"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { ChevronDownIcon } from "@/components/icons";
import type { DocSection } from "@/lib/docs/nav";
import { cn } from "@/lib/utils";

export function DocsLinks({ sections, pathname }: { sections: DocSection[]; pathname: string | null }) {
  return (
    <nav aria-label="Docs" className="space-y-7">
      {sections.map((section) => (
        <div key={section.title}>
          <p className="text-muted-foreground px-3 text-xs font-semibold tracking-[0.12em] uppercase">{section.title}</p>
          <ul className="mt-2 space-y-0.5">
            {section.links.map((link) => (
              <li key={link.href}>
                <Link
                  href={link.href}
                  aria-current={pathname === link.href ? "page" : undefined}
                  className="hover:bg-accent aria-[current=page]:bg-primary aria-[current=page]:text-primary-foreground text-foreground/75 flex min-h-9 items-center rounded-full px-3 text-sm font-medium transition-colors"
                >
                  {link.label}
                </Link>
              </li>
            ))}
          </ul>
        </div>
      ))}
    </nav>
  );
}

export function DocsNav({ sections }: { sections: DocSection[] }) {
  return <DocsLinks sections={sections} pathname={usePathname()} />;
}

/** On a phone the contents fold into one row that names the page. */
export function DocsMenu({ sections, className }: { sections: DocSection[]; className?: string }) {
  const pathname = usePathname();
  const here = sections.flatMap((section) => section.links).find((link) => link.href === pathname);
  return (
    <details key={pathname} className={cn("group border-b", className)}>
      <summary className="flex h-12 cursor-pointer list-none items-center justify-between px-4 text-sm font-medium [&::-webkit-details-marker]:hidden">
        {here?.label ?? "Docs"}
        <ChevronDownIcon className="size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none" aria-hidden />
      </summary>
      <div className="max-h-[70dvh] overflow-y-auto px-1 pt-2 pb-6">
        <DocsLinks sections={sections} pathname={pathname} />
      </div>
    </details>
  );
}
