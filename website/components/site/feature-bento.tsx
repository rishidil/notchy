"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { Check, X } from "lucide-react";
import { FEATURES, type Feature } from "@/lib/features";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/**
 * The feature overview as a bento grid. Screenshots are shown at the size the notch really appears on a Mac
 * (1560 px images at 2x = 780 CSS px wide), cropped around each feature's `focus`, so the text in them stays
 * readable. Clicking a tile opens it full size.
 */

/** Big tiles for the headline features; everything else is a regular tile. */
const SPANS: Record<string, string> = {
  claude: "sm:col-span-2 lg:col-span-4",
  voice: "lg:col-span-2",
  actions: "lg:col-span-2",
  brief: "sm:col-span-2 lg:col-span-4",
  home: "lg:col-span-3",
  agents: "lg:col-span-3",
};

/** Things a screenshot can't show, as plain type. */
const EXTRAS = [
  { stat: "~0%", name: "CPU at idle", text: "Native SwiftUI and AppKit, no dependencies. Slows itself down if it ever gets busy." },
  { stat: "0", name: "Accounts or trackers", text: "Everything runs on your Mac. On-device AI answers never leave it." },
  { stat: "MIT", name: "Free and open source", text: "Read every line on GitHub. No subscription, no ads." },
];

const NATURAL_WIDTH = 780; // CSS px: the screenshots are 1560 px wide at 2x

function Shot({ f, big }: { f: Feature; big: boolean }) {
  const height = (f.shotHeight / 1560) * NATURAL_WIDTH;
  // Never taller than the screenshot itself, so there's no empty band under it.
  const area = Math.min(big ? 300 : 220, Math.floor(height) - 6);
  return (
    <div className="relative mx-5 mt-auto overflow-hidden rounded-t-[14px] ring-1 ring-white/[0.06]" style={{ height: area }}>
      <Image
        src={asset(`/screenshots/${f.screenshot}`)}
        alt=""
        width={1560}
        height={f.shotHeight}
        loading="lazy"
        decoding="async"
        sizes="780px"
        className="absolute top-0 max-w-none motion-safe:transition-transform motion-safe:duration-500 motion-safe:ease-out motion-safe:group-hover:-translate-y-1.5"
        style={{
          width: NATURAL_WIDTH,
          height,
          // Centre on the feature's focus, but never leave a gap at either edge of the tile.
          left: `clamp(calc(100% - ${NATURAL_WIDTH}px), calc(50% - ${f.focus * NATURAL_WIDTH}px), 0px)`,
        }}
      />
      {/* Soft fade where the screenshot runs off the tile. */}
      <div className="pointer-events-none absolute inset-x-0 bottom-0 h-10 bg-gradient-to-t from-[#101013] to-transparent" />
    </div>
  );
}

export function FeatureBento() {
  const [open, setOpen] = useState<Feature | null>(null);
  const dialog = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const d = dialog.current;
    if (!d) return;
    if (open && !d.open) d.showModal();
    if (!open && d.open) d.close();
  }, [open]);

  return (
    <>
      <div className="mt-24 grid gap-3 sm:grid-cols-2 lg:grid-cols-6">
        {FEATURES.map((f) => {
          const span = SPANS[f.id] ?? "lg:col-span-2";
          const big = span.includes("col-span-4") || span.includes("col-span-3");
          return (
            <button
              key={f.id}
              type="button"
              onClick={() => setOpen(f)}
              aria-label={`${f.name}: ${f.tagline} Open full size`}
              className={cn(
                "reveal group relative flex flex-col overflow-hidden rounded-[24px] bg-white/[0.04] text-center outline-none transition-colors duration-300 hover:bg-white/[0.065] focus-visible:ring-2 focus-visible:ring-white/40",
                span
              )}
            >
              <div className="px-6 pb-6 pt-7">
                <div className={cn("font-semibold tracking-[-0.015em] text-foreground", big ? "text-[22px]" : "text-[19px]")}>
                  {f.name}
                </div>
                <div className="mt-1 text-[14px] text-muted-foreground">{f.tagline}</div>
              </div>
              <Shot f={f} big={big} />
            </button>
          );
        })}
        {EXTRAS.map((e, i) => (
          <div
            key={e.name}
            className={cn(
              "reveal flex min-h-[220px] flex-col justify-between rounded-[24px] bg-white/[0.04] p-7 text-left lg:col-span-2",
              i === EXTRAS.length - 1 && "sm:col-span-2 lg:col-span-2"
            )}
          >
            <div className="text-[56px] font-semibold leading-none tracking-[-0.04em] text-foreground">{e.stat}</div>
            <div>
              <div className="text-[19px] font-semibold tracking-[-0.01em]">{e.name}</div>
              <div className="mt-1 text-[14px] leading-relaxed text-muted-foreground">{e.text}</div>
            </div>
          </div>
        ))}
      </div>

      {/* Full-size view. A native dialog: focus is trapped, Esc closes it, nothing extra to load. */}
      <dialog
        ref={dialog}
        onClose={() => setOpen(null)}
        onClick={(e) => { if (e.target === dialog.current) setOpen(null); }}
        aria-label={open ? `${open.name} full size` : undefined}
        className="m-auto w-[min(1100px,calc(100vw-32px))] max-w-none rounded-[28px] border border-white/10 bg-[#0b0b10] p-0 text-foreground shadow-[0_40px_120px_-20px_rgb(0_0_0/0.9)] backdrop:bg-black/70 backdrop:backdrop-blur-sm"
      >
        {open && (
          <div className="p-5 sm:p-8">
            <div className="flex items-start justify-between gap-4">
              <div>
                <div className="text-sm font-medium" style={{ color: open.color }}>{open.name}</div>
                <h3 className="mt-1 text-balance text-2xl font-semibold tracking-tight sm:text-3xl">{open.tagline}</h3>
              </div>
              <button
                type="button"
                onClick={() => setOpen(null)}
                aria-label="Close"
                className="grid size-9 shrink-0 place-items-center rounded-full bg-white/[0.08] text-muted-foreground transition-colors hover:bg-white/[0.14] hover:text-foreground"
              >
                <X className="size-4" />
              </button>
            </div>
            <div className="mt-6 overflow-hidden rounded-2xl ring-1 ring-white/10">
              <Image
                src={asset(`/screenshots/${open.screenshot}`)}
                alt={`${open.name} in Notchy`}
                width={1560}
                height={open.shotHeight}
                sizes="(min-width: 1100px) 1036px, 100vw"
                className="h-auto w-full"
              />
            </div>
            <div className="mt-6 grid gap-6 md:grid-cols-2 md:gap-10">
              <p className="text-pretty text-base leading-relaxed text-muted-foreground">{open.description}</p>
              <ul className="flex flex-col gap-2.5 text-[15px]">
                {open.points.map((p) => (
                  <li key={p} className="flex items-start gap-3">
                    <span className="mt-0.5 grid size-5 shrink-0 place-items-center rounded-full" style={{ background: `${open.color}26`, color: open.color }}>
                      <Check className="size-3" strokeWidth={3} />
                    </span>
                    <span className="text-foreground/90">{p}</span>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        )}
      </dialog>
    </>
  );
}
