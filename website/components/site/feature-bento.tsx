"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { Check, ChevronLeft, ChevronRight, X } from "lucide-react";
import { CATEGORIES, FEATURES, type Feature, type FeatureCategory } from "@/lib/features";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/**
 * The feature explorer: every feature appears once, as a tile.
 * - Category chips narrow the grid (All, AI, Everyday, Music, Your Mac).
 * - Tiles show screenshots at the size the notch really appears on a Mac (1560 px images at 2x = 780 CSS px),
 *   cropped around each feature's `focus`, so the text in them stays readable.
 * - Clicking a tile opens the showcase: the full screenshot, the story and the details, with arrows (and ← →)
 *   to flip through the features in the current category.
 */

type Filter = "all" | FeatureCategory;

// Tile widths (flex-wrap, gap 12 px). Written out in full so Tailwind can see them.
const W = {
  full: "w-full",
  smHalf: "sm:w-[calc((100%-12px)/2)]",
  smFull: "sm:w-full",
  lgThird: "lg:w-[calc((100%-24px)/3)]",
  lgHalf: "lg:w-[calc((100%-12px)/2)]",
  lgTwoThirds: "lg:w-[calc((200%-12px)/3)]",
};

/** The "All" layout: headline features get bigger tiles, and every row is full. */
const ALL_LAYOUT: Record<string, { cls: string; big: boolean }> = {
  claude: { cls: cn(W.smFull, W.lgTwoThirds), big: true },
  actions: { cls: cn(W.smHalf, W.lgThird), big: false },
  voice: { cls: cn(W.smHalf, W.lgThird), big: false },
  brief: { cls: cn(W.smFull, W.lgTwoThirds), big: true },
  home: { cls: cn(W.smHalf, W.lgHalf), big: true },
  agents: { cls: cn(W.smHalf, W.lgHalf), big: true },
};

function layout(f: Feature, filter: Filter, count: number) {
  if (filter === "all") return ALL_LAYOUT[f.id] ?? { cls: cn(W.smHalf, W.lgThird), big: false };
  // Filtered: even sizes; 2 or 4 tiles sit in halves, otherwise thirds. A partial last row is centered.
  const halves = count === 2 || count === 4;
  return { cls: cn(W.smHalf, halves ? W.lgHalf : W.lgThird), big: halves };
}

/** Things a screenshot can't show, as plain type. Shown under "All". */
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
    // Grows to fill a tile that sits beside a taller one, up to the screenshot's own height.
    <div
      className="relative mx-5 mt-auto flex-1 overflow-hidden rounded-t-[14px] ring-1 ring-white/[0.06]"
      style={{ minHeight: area, maxHeight: Math.floor(height) - 6 }}
    >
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

function Chip({ active, onClick, children, count }: { active: boolean; onClick: () => void; children: React.ReactNode; count: number }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={cn(
        "inline-flex h-9 items-center gap-2 rounded-full border px-4 text-[13px] font-medium outline-none transition-colors focus-visible:ring-2 focus-visible:ring-white/40",
        active
          ? "border-white/20 bg-white/[0.1] text-foreground"
          : "border-white/[0.08] bg-white/[0.02] text-muted-foreground hover:border-white/15 hover:text-foreground"
      )}
    >
      {children}
      <span className={cn("tabular-nums", active ? "text-foreground/60" : "text-muted-foreground/60")}>{count}</span>
    </button>
  );
}

export function FeatureBento() {
  const [filter, setFilter] = useState<Filter>("all");
  const [open, setOpen] = useState<Feature | null>(null);
  const dialog = useRef<HTMLDialogElement>(null);

  const shown = filter === "all" ? FEATURES : FEATURES.filter((f) => f.category === filter);
  const index = open ? shown.findIndex((f) => f.id === open.id) : -1;
  const step = (by: number) => {
    if (index < 0) return;
    setOpen(shown[(index + by + shown.length) % shown.length]);
  };

  useEffect(() => {
    const d = dialog.current;
    if (!d) return;
    if (open && !d.open) d.showModal();
    if (!open && d.open) d.close();
  }, [open]);

  return (
    <>
      <div role="group" aria-label="Filter features" className="reveal mt-14 flex flex-wrap justify-center gap-2 sm:mt-16">
        <Chip active={filter === "all"} onClick={() => setFilter("all")} count={FEATURES.length}>All</Chip>
        {CATEGORIES.map((c) => (
          <Chip
            key={c.id}
            active={filter === c.id}
            onClick={() => setFilter(c.id)}
            count={FEATURES.filter((f) => f.category === c.id).length}
          >
            {c.name}
          </Chip>
        ))}
      </div>

      <div key={filter} className="mt-8 flex flex-wrap justify-center gap-3 motion-safe:animate-in motion-safe:fade-in-0 motion-safe:duration-300">
        {shown.map((f) => {
          const { cls, big } = layout(f, filter, shown.length);
          return (
            <button
              key={f.id}
              type="button"
              onClick={() => setOpen(f)}
              aria-label={`${f.name}: ${f.tagline} Open full size`}
              className={cn(
                "reveal group relative flex flex-col overflow-hidden rounded-[24px] bg-white/[0.04] text-center outline-none transition-colors duration-300 hover:bg-white/[0.065] focus-visible:ring-2 focus-visible:ring-white/40",
                W.full,
                cls
              )}
            >
              {/* A hairline in the feature's colour lights up on hover. */}
              <span
                aria-hidden
                className="pointer-events-none absolute inset-x-10 top-0 h-px opacity-0 transition-opacity duration-300 group-hover:opacity-100 group-focus-visible:opacity-100"
                style={{ background: `linear-gradient(90deg, transparent, ${f.color}, transparent)` }}
              />
              <div className="px-6 pb-6 pt-7">
                <div
                  className={cn(
                    "inline-flex items-center gap-2 font-semibold tracking-[-0.015em] text-foreground",
                    big ? "text-[22px]" : "text-[19px]"
                  )}
                >
                  <f.icon aria-hidden className={big ? "size-5" : "size-[18px]"} style={{ color: f.color }} />
                  {f.name}
                </div>
                <div className="mt-1 text-[14px] text-muted-foreground">{f.tagline}</div>
              </div>
              <Shot f={f} big={big} />
            </button>
          );
        })}
        {filter === "all" &&
          EXTRAS.map((e, i) => (
            <div
              key={e.name}
              className={cn(
                "reveal flex min-h-[220px] flex-col justify-between rounded-[24px] bg-white/[0.04] p-7 text-left",
                W.full,
                i === EXTRAS.length - 1 ? W.smFull : W.smHalf,
                W.lgThird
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

      {/* The showcase. A native dialog: focus is trapped, Esc closes it, nothing extra to load. */}
      <dialog
        ref={dialog}
        onClose={() => setOpen(null)}
        onClick={(e) => { if (e.target === dialog.current) setOpen(null); }}
        onKeyDown={(e) => {
          if (e.key === "ArrowRight") { e.preventDefault(); step(1); }
          if (e.key === "ArrowLeft") { e.preventDefault(); step(-1); }
        }}
        aria-label={open ? `${open.name} full size` : undefined}
        className="m-auto w-[min(1100px,calc(100vw-32px))] max-w-none overflow-x-hidden rounded-[28px] border border-white/10 bg-[#0b0b10] p-0 text-foreground shadow-[0_40px_120px_-20px_rgb(0_0_0/0.9)] backdrop:bg-black/70 backdrop:backdrop-blur-sm"
      >
        {open && (
          <div className="p-5 sm:p-8">
            <div className="flex items-start justify-between gap-4">
              <div>
                <div className="flex items-center gap-2 text-sm font-medium" style={{ color: open.color }}>
                  <open.icon aria-hidden className="size-4" />
                  {open.name}
                </div>
                <h3 className="mt-1 text-balance text-2xl font-semibold tracking-tight sm:text-3xl">{open.tagline}</h3>
              </div>
              <div className="flex shrink-0 items-center gap-2">
                {shown.length > 1 && (
                  <>
                    <NavButton label="Previous feature" onClick={() => step(-1)}><ChevronLeft className="size-4" /></NavButton>
                    <NavButton label="Next feature" onClick={() => step(1)}><ChevronRight className="size-4" /></NavButton>
                  </>
                )}
                <NavButton label="Close" onClick={() => setOpen(null)}><X className="size-4" /></NavButton>
              </div>
            </div>

            <div key={open.id} className="motion-safe:animate-in motion-safe:fade-in-0 motion-safe:duration-300">
              <div className="relative mt-6">
                {/* The feature's colour, glowing softly behind the screenshot. */}
                <div
                  aria-hidden
                  className="pointer-events-none absolute -inset-x-6 -inset-y-10 opacity-40 blur-3xl"
                  style={{ background: `radial-gradient(50% 50% at 50% 50%, ${open.color}55, transparent 70%)` }}
                />
                <div className="relative overflow-hidden rounded-2xl ring-1 ring-white/10">
                  <Image
                    src={asset(`/screenshots/${open.screenshot}`)}
                    alt={`${open.name} in Notchy`}
                    width={1560}
                    height={open.shotHeight}
                    sizes="(min-width: 1100px) 1036px, 100vw"
                    className="h-auto w-full"
                  />
                </div>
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

            {shown.length > 1 && index >= 0 && (
              <div className="mt-8 flex items-center justify-between gap-4 border-t border-white/[0.06] pt-5 text-sm text-muted-foreground">
                <span className="tabular-nums">{index + 1} of {shown.length}</span>
                <button
                  type="button"
                  onClick={() => step(1)}
                  className="inline-flex items-center gap-1.5 rounded-full underline-offset-4 outline-none hover:text-foreground hover:underline focus-visible:ring-2 focus-visible:ring-white/40"
                >
                  Next: {shown[(index + 1) % shown.length].name}
                  <ChevronRight className="size-4" />
                </button>
              </div>
            )}
          </div>
        )}
      </dialog>
    </>
  );
}

function NavButton({ label, onClick, children }: { label: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      className="grid size-9 place-items-center rounded-full bg-white/[0.08] text-muted-foreground outline-none transition-colors hover:bg-white/[0.14] hover:text-foreground focus-visible:ring-2 focus-visible:ring-white/40"
    >
      {children}
    </button>
  );
}
