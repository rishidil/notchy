import { SectionHeading } from "@/components/site/section-heading";
import { Showcase } from "@/components/site/showcase";
import { FEATURES } from "@/lib/features";

export function Features() {
  return (
    <section id="features" className="relative scroll-mt-16 py-20 sm:py-28">
      <div className="mx-auto max-w-5xl px-4 sm:px-6">
        <SectionHeading
          eyebrow="Features"
          title={
            <>
              One notch. <span className="text-brand">{FEATURES.length} superpowers.</span>
            </>
          }
          description="Hover the notch to open it. When something's happening, it shows a live activity, then gets out of your way."
        />
        <Showcase />
      </div>
    </section>
  );
}
