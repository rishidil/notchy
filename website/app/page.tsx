import { Faq } from "@/components/site/faq";
import { Features } from "@/components/site/features";
import { Footer } from "@/components/site/footer";
import { Hero } from "@/components/site/hero";
import { Install } from "@/components/site/install";
import { Nav } from "@/components/site/nav";
import { SITE } from "@/lib/site";

// Structured data for search engines. Only facts that stay true from release to release (no version number).
const softwareApplication = {
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  name: SITE.name,
  description: SITE.description,
  url: SITE.url,
  image: SITE.shareImage,
  screenshot: SITE.shareImage,
  applicationCategory: "UtilitiesApplication",
  operatingSystem: "macOS 14 or later",
  downloadUrl: SITE.downloadUrl,
  installUrl: SITE.downloadUrl,
  license: SITE.licenseUrl,
  isAccessibleForFree: true,
  offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
};

export default function Home() {
  return (
    <>
      <script
        type="application/ld+json"
        // Static, trusted JSON built above; "<" is escaped so the text can't close the script tag.
        dangerouslySetInnerHTML={{ __html: JSON.stringify(softwareApplication).replace(/</g, "\\u003c") }}
      />
      <Nav />
      <main className="flex-1">
        <Hero />
        <Features />
        <Install />
        <Faq />
      </main>
      <Footer />
    </>
  );
}
