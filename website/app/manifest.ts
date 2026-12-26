import type { MetadataRoute } from "next";
import { SITE, asset } from "@/lib/site";

export const dynamic = "force-static";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: SITE.name,
    short_name: SITE.name,
    description: SITE.description,
    start_url: asset("/"),
    scope: asset("/"),
    display: "browser",
    background_color: "#060608",
    theme_color: "#060608",
    icons: [
      { src: asset("/icon-192.png"), sizes: "192x192", type: "image/png" },
      { src: asset("/icon.png"), sizes: "512x512", type: "image/png" },
    ],
  };
}
