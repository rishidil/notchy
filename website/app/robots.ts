import type { MetadataRoute } from "next";
import { SITE } from "@/lib/site";

export const dynamic = "force-static";

// Crawlers read robots.txt only at a domain's root. On GitHub Pages the site sits under /notchy, so this file
// matters once the site moves to its own domain; until then, submit the sitemap in Google Search Console.
export default function robots(): MetadataRoute.Robots {
  return {
    rules: { userAgent: "*", allow: "/" },
    sitemap: `${SITE.url}sitemap.xml`,
  };
}
