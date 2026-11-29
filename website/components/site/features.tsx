"use client";

import { useRef, useState } from "react";
import { Check } from "lucide-react";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { FeatureBento } from "@/components/site/feature-bento";
import { Screenshot } from "@/components/site/screenshot";
import { SectionHeading } from "@/components/site/section-heading";
import { FEATURES } from "@/lib/features";


export function Features() {
  const [active, setActive] = useState(FEATURES[0].id);
  const showcaseRef = useRef<HTMLDivElement>(null);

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
          description="Hover the notch to expand it. When something's happening, it grows a live activity — then gets out of your way."
        />

        <div ref={showcaseRef} className="reveal mt-14 scroll-mt-24 sm:mt-16">
          <Tabs value={active} onValueChange={setActive} className="gap-8">
            <TabsList
              aria-label="Features"
              className="mx-auto flex w-full max-w-full flex-wrap justify-center gap-1.5 rounded-none bg-transparent p-0 group-data-horizontal/tabs:h-auto"
            >
              {FEATURES.map((f) => (
                <TabsTrigger
                  key={f.id}
                  value={f.id}
                  className="h-8 flex-none rounded-full border-white/[0.08] bg-white/[0.02] px-2.5 text-[12px] sm:h-9 sm:px-3.5 sm:text-[13px] data-active:border-white/20 data-active:bg-white/[0.09] dark:data-active:border-white/20 dark:data-active:bg-white/[0.09]"
                >
                  <f.icon style={{ color: f.color }} />
                  {f.name}
                </TabsTrigger>
              ))}
            </TabsList>

            {FEATURES.map((f) => (
              <TabsContent
                key={f.id}
                value={f.id}
                className="animate-in fade-in-0 slide-in-from-bottom-2 duration-500"
              >
                <div className="relative">
                  <div
                    className="pointer-events-none absolute inset-x-0 -inset-y-12 -z-10 opacity-40 blur-3xl sm:-inset-x-10"
                    style={{
                      background: `radial-gradient(50% 50% at 50% 50%, ${f.color}55, transparent 70%)`,
                    }}
                  />
                  <Screenshot
                    file={f.screenshot}
                    alt={`${f.name} — Notchy screenshot`}
                    width={1520}
                    height={520}
                    eager={f.id === FEATURES[0].id}
                  />
                </div>

                <div className="mt-8 grid gap-6 md:mt-10 md:grid-cols-2 md:gap-12">
                  <div>
                    <div className="flex items-center gap-3">
                      <span
                        className="grid size-9 place-items-center rounded-xl border border-white/10"
                        style={{ background: `${f.color}1f`, color: f.color }}
                      >
                        <f.icon className="size-[18px]" />
                      </span>
                      <span className="text-sm font-medium text-muted-foreground">{f.name}</span>
                    </div>
                    <h3 className="mt-4 text-balance text-2xl font-semibold tracking-tight sm:text-3xl">
                      {f.tagline}
                    </h3>
                    <p className="mt-3 text-pretty text-base leading-relaxed text-muted-foreground">
                      {f.description}
                    </p>
                  </div>
                  <ul className="flex flex-col justify-center gap-3 text-[15px]">
                    {f.points.map((p) => (
                      <li key={p} className="flex items-start gap-3">
                        <span
                          className="mt-0.5 grid size-5 shrink-0 place-items-center rounded-full"
                          style={{ background: `${f.color}26`, color: f.color }}
                        >
                          <Check className="size-3" strokeWidth={3} />
                        </span>
                        <span className="text-foreground/90">{p}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              </TabsContent>
            ))}
          </Tabs>
        </div>

        <FeatureBento />
      </div>
    </section>
  );
}
