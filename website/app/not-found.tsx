import type { Metadata } from "next";
import { Footer } from "@/components/site/footer";
import { Nav } from "@/components/site/nav";
import { Button } from "@/components/ui/button";
import { asset } from "@/lib/site";

// GitHub Pages serves this as 404.html for any missing address under /notchy, so a mistyped or old link still
// lands somewhere that looks like Notchy and leads back home. Next adds the noindex tag itself.
export const metadata: Metadata = {
  title: "Page not found — Notchy",
  alternates: { canonical: null },
};

export default function NotFound() {
  return (
    <>
      <Nav />
      <main className="mx-auto flex w-full max-w-2xl flex-1 flex-col items-center justify-center px-4 py-24 text-center sm:px-6">
        <p className="text-sm font-medium text-muted-foreground">404</p>
        <h1 className="mt-3 text-balance text-4xl font-semibold tracking-tight sm:text-5xl">This page isn&rsquo;t here.</h1>
        <p className="mt-4 text-pretty text-lg leading-relaxed text-muted-foreground">
          The link may be old or mistyped. Everything about Notchy is on the home page.
        </p>
        <Button asChild size="lg" className="mt-8 h-12 rounded-full px-7 text-base font-semibold">
          <a href={asset("/")}>Go to the home page</a>
        </Button>
      </main>
      <Footer />
    </>
  );
}
