import { FeatureBento } from "@/components/site/feature-bento";
import { SectionHeading } from "@/components/site/section-heading";

export function Features() {
  return (
    <section id="features" className="relative py-20 sm:py-28">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeading
          eyebrow="Features"
          title={
            <>
              One notch. <span className="text-brand">Eighteen superpowers.</span>
            </>
          }
          description="Hover the notch to expand it. When something's happening, it grows a live activity, then gets out of your way. Tap any feature to see it up close."
        />
        <FeatureBento />
      </div>
    </section>
  );
}
