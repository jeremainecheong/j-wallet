import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AskUs } from "@/components/help/AskUs";
import { Body } from "@/components/help/Body";
import { ArticleLink } from "@/components/help/HelpSearch";
import { ArrowLeft } from "@/components/icons";
import { Band, PAGE } from "@/components/site/Band";
import { cn } from "@/lib/utils";
import { article, ARTICLES } from "@/lib/help/articles";

type Props = { params: Promise<{ slug: string }> };

export const generateStaticParams = () => ARTICLES.map(({ slug }) => ({ slug }));

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const found = article((await params).slug);
  return found ? { title: `${found.title} · Help`, description: found.summary } : { title: "Help" };
}

export default async function ArticlePage({ params }: Props) {
  const found = article((await params).slug);
  if (!found) notFound();
  const others = ARTICLES.filter((one) => one.section === found.section && one.slug !== found.slug).slice(0, 4);
  return (
    <>
      <article>
        <Band>
          <Link href="/help" className="text-muted-foreground hover:text-foreground inline-flex items-center gap-2 py-2 text-sm">
            <ArrowLeft className="size-4" aria-hidden /> All help
          </Link>
          <h1 className="font-display mt-4 max-w-3xl text-[2.2rem] leading-[1.08] text-balance break-words md:text-[3.25rem]">{found.title}</h1>
          <p className="text-muted-foreground mt-4 max-w-2xl text-lg text-pretty">{found.summary}</p>
        </Band>
        <div className={cn(PAGE, "pt-10 md:pt-14")}>
          <Body blocks={found.body} />
        </div>
      </article>
      <div className={PAGE}>
        {others.length > 0 && (
          <nav aria-label={found.section} className="mt-16 max-w-2xl">
            <h2 className="text-muted-foreground text-sm font-medium">{found.section}</h2>
            <ul className="mt-2 divide-y border-y">
              {others.map((one) => (
                <li key={one.slug}>
                  <ArticleLink {...one} />
                </li>
              ))}
            </ul>
          </nav>
        )}
        <AskUs topic={found.audience === "shops" ? "shop" : undefined} />
      </div>
    </>
  );
}
