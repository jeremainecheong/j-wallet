import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";

export default function HelpLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-dvh flex-col">
      <PublicHeader over="band" />
      <main className="flex-1 pb-20 md:pb-28">{children}</main>
      <PublicFooter />
    </div>
  );
}
