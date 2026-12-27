import { FirstLaunch } from "@/components/site/first-launch";
import { MacOnlyNotice } from "@/components/site/mac-only";
import { Download } from "lucide-react";
import { Button } from "@/components/ui/button";
import { SectionHeading } from "@/components/site/section-heading";
import { SITE, asset } from "@/lib/site";

const steps = [
  <>
    Open <span className="font-mono text-[0.92em] text-foreground/90">Notchy.dmg</span> and drag Notchy to{" "}
    <b className="font-medium text-foreground">Applications</b>.
  </>,
  <>
    Open it. The first time, macOS asks you to confirm in{" "}
    <a href="#first-launch" className="text-foreground underline underline-offset-4">
      Privacy &amp; Security
    </a>
    .
  </>,
  <>
    Pick your tabs, then click <b className="font-medium text-foreground">Allow All</b> so no feature stops to ask later.
  </>,
];

export function Install() {
  return (
    <section id="download" className="relative py-20 [contain-intrinsic-size:auto_1600px] [content-visibility:auto] sm:py-28">
      <div className="pointer-events-none absolute inset-x-0 top-0 -z-10 h-[600px] bg-[radial-gradient(45%_50%_at_50%_0%,rgb(92_107_255/0.16),transparent)]" />
      <div className="mx-auto max-w-5xl px-4 sm:px-6">
        <SectionHeading
          eyebrow="Download"
          title={
            <>
              Free. <span className="text-brand">Set up in a minute.</span>
            </>
          }
          description="No account, no subscription and no ads. No Terminal needed."
        />

        <div className="reveal mt-10 flex flex-col items-center gap-4 text-center">
          <Button asChild size="lg" className="cta-glow h-12 rounded-full px-7 text-base font-semibold pointer-coarse:hidden">
            <a href={SITE.downloadUrl}>
              <Download className="size-5" />
              Download for Mac — Free
            </a>
          </Button>
          <MacOnlyNotice className="hidden pointer-coarse:flex" />
          <p className="text-xs text-muted-foreground/80">
            {SITE.requirements} ·{" "}
            <a href={SITE.releasesUrl} target="_blank" rel="noreferrer" className="underline underline-offset-4 hover:text-foreground">
              All releases
            </a>{" "}
            ·{" "}
            <a href={asset("/docs/#build")} className="underline underline-offset-4 hover:text-foreground">
              Build from source
            </a>
          </p>
        </div>

        <ol className="reveal mx-auto mt-12 grid max-w-4xl gap-6 sm:grid-cols-3 sm:gap-8">
          {steps.map((body, i) => (
            <li key={i} className="flex gap-3 text-[15px] leading-relaxed text-muted-foreground sm:flex-col sm:items-center sm:text-center">
              <span className="grid size-8 shrink-0 place-items-center rounded-full border border-white/15 text-sm font-semibold text-foreground">
                {i + 1}
              </span>
              <p>{body}</p>
            </li>
          ))}
        </ol>

        <FirstLaunch />
      </div>
    </section>
  );
}
