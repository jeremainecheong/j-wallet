import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AskUsLine } from "@/components/help/AskUs";
import { Body } from "@/components/help/Body";
import { ArticleLink } from "@/components/help/HelpSearch";
import { ArrowLeft } from "@/components/icons";
import { BackLink } from "@/components/shell/BackTo";
import { PAGE } from "@/components/site/page";
import { PublicPage } from "@/components/site/PublicPage";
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
    <PublicPage>
      <div className={cn(PAGE, "pt-6 md:pt-12")}>
        <div className="mx-auto max-w-[42.5rem]">
          <article>
            <BackLink href="/help" className="text-muted-foreground hover:text-foreground inline-flex min-h-11 items-center gap-2">
              <ArrowLeft className="size-4" aria-hidden /> All help
            </BackLink>
            <h1 className="font-display mt-5 text-[2.35rem] leading-[0.94] text-balance break-words md:mt-8 md:text-[3.25rem]">{found.title}</h1>
            <p className="text-muted-foreground mt-4 mb-9 text-lg text-pretty md:mt-5 md:mb-11 md:text-xl">{found.summary}</p>
            <Body blocks={found.body} />
          </article>
          {others.length > 0 && (
            <nav aria-labelledby="others" className="mt-16 md:mt-20">
              <h2 id="others" className="font-display text-[1.6rem] leading-[1.02]">
                Also worth reading
              </h2>
              <ul className="mt-3 divide-y">
                {others.map((one) => (
                  <li key={one.slug}>
                    <ArticleLink {...one} />
                  </li>
                ))}
              </ul>
            </nav>
          )}
          <AskUsLine topic={found.audience === "shops" ? "shop" : undefined} />
        </div>
      </div>
    </PublicPage>
  );
}
