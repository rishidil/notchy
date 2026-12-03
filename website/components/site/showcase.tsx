"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { Clip } from "@/components/site/clip";
import { CATEGORIES, FEATURES } from "@/lib/features";
import { cn } from "@/lib/utils";

/**
 * Every feature in one row of same-size boxes, each with a clip of it being used.
 * Category tabs and feature tabs jump to a box; swiping, scrolling sideways and the arrows move between them, and
 * the tabs follow. Only the box in view plays.
 */
export function Showcase() {
  const track = useRef<HTMLDivElement>(null);
  const [index, setIndex] = useState(0);
  // While a tab click scrolls several boxes, the boxes passed on the way don't count (or start loading).
  const jumping = useRef<number | null>(null);
  const active = FEATURES[index];

  const go = useCallback((i: number) => {
    const el = track.current;
    if (!el) return;
    const next = Math.max(0, Math.min(FEATURES.length - 1, i));
    const smooth = !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    jumping.current = smooth ? next : null;
    window.setTimeout(() => (jumping.current = null), 1200);
    el.scrollTo({ left: next * el.clientWidth, behavior: smooth ? "smooth" : "auto" });
    setIndex(next);
  }, []);

  // The box in view decides the selected tabs (swipes, trackpad scrolling, keyboard).
  useEffect(() => {
    const el = track.current;
    if (!el) return;
    let frame = 0;
    const onScroll = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        const i = Math.round(el.scrollLeft / el.clientWidth);
        if (jumping.current !== null) {
          if (i !== jumping.current) return;
          jumping.current = null;
        }
        setIndex(i);
      });
    };
    el.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      el.removeEventListener("scroll", onScroll);
      cancelAnimationFrame(frame);
    };
  }, []);

  const inCategory = FEATURES.filter((f) => f.category === active.category);

  return (
    <div className="mt-12">
      {/* Categories */}
      <div role="tablist" aria-label="Feature groups" className="reveal mx-auto flex w-fit gap-1 rounded-full border border-white/10 bg-white/[0.03] p-1">
        {CATEGORIES.map((c) => {
          const selected = c.id === active.category;
          return (
            <button
              key={c.id}
              type="button"
              role="tab"
              aria-selected={selected}
              onClick={() => go(FEATURES.findIndex((f) => f.category === c.id))}
              className={cn(
                "rounded-full px-4 py-1.5 text-sm font-medium transition-colors sm:px-5",
                selected ? "bg-white text-black" : "text-muted-foreground hover:text-foreground"
              )}
            >
              {c.name}
            </button>
          );
        })}
      </div>

      {/* Features in this group */}
      <div role="tablist" aria-label={`${CATEGORIES.find((c) => c.id === active.category)?.name} features`} className="reveal mt-4 flex flex-wrap justify-center gap-2">
        {inCategory.map((f) => {
          const i = FEATURES.indexOf(f);
          const selected = i === index;
          return (
            <button
              key={f.id}
              type="button"
              role="tab"
              aria-selected={selected}
              aria-controls={`feature-${f.id}`}
              onClick={() => go(i)}
              className={cn(
                "rounded-full border px-3.5 py-1.5 text-[13px] transition-colors",
                selected
                  ? "border-white/25 bg-white/[0.1] text-foreground"
                  : "border-white/[0.08] text-muted-foreground hover:border-white/15 hover:text-foreground"
              )}
            >
              {f.name}
            </button>
          );
        })}
      </div>

      {/* Boxes */}
      <div className="reveal relative mt-8">
        <div
          ref={track}
          tabIndex={0}
          aria-label="Features"
          aria-roledescription="carousel"
          onKeyDown={(e) => {
            if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
            e.preventDefault();
            go(index + (e.key === "ArrowRight" ? 1 : -1));
          }}
          className="flex snap-x snap-mandatory overflow-x-auto overscroll-x-contain rounded-3xl [scrollbar-width:none] focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-white/60 [&::-webkit-scrollbar]:hidden"
        >
          {FEATURES.map((f, i) => (
            <section
              key={f.id}
              id={`feature-${f.id}`}
              role="tabpanel"
              aria-roledescription="slide"
              aria-label={`${i + 1} of ${FEATURES.length}: ${f.name}`}
              inert={i !== index}
              className="w-full shrink-0 snap-center snap-always"
            >
              <Clip name={f.clip} alt={f.alt} active={i === index} />
              <div className="mx-auto mt-6 max-w-2xl px-2 text-center">
                <h3 className="text-balance text-xl font-semibold tracking-tight sm:text-2xl">{f.tagline}</h3>
                <p className="mt-2 text-pretty text-[15px] leading-relaxed text-muted-foreground">{f.description}</p>
                {f.note ? <p className="mt-2 text-[13px] text-muted-foreground">{f.note}</p> : null}
              </div>
            </section>
          ))}
        </div>

        {/* Arrows sit on the box edges, centred on it (the box is 20:9 of the track width). Phones swipe instead. */}
        <div className="pointer-events-none absolute inset-x-0 top-0 hidden aspect-[20/9] items-center justify-between sm:-mx-5 sm:flex">
          <Arrow label="Previous feature" disabled={index === 0} onClick={() => go(index - 1)}>
            <ChevronLeft className="size-5" />
          </Arrow>
          <Arrow label="Next feature" disabled={index === FEATURES.length - 1} onClick={() => go(index + 1)}>
            <ChevronRight className="size-5" />
          </Arrow>
        </div>
      </div>

      <p className="mt-4 text-center text-xs text-muted-foreground tabular-nums" aria-live="polite">
        {index + 1} of {FEATURES.length} · {active.name}
      </p>
    </div>
  );
}

function Arrow({
  label,
  disabled,
  onClick,
  children,
}: {
  label: string;
  disabled: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      disabled={disabled}
      onClick={onClick}
      className="pointer-events-auto grid size-10 place-items-center rounded-full border border-white/15 bg-[#060608]/80 text-white/85 backdrop-blur transition hover:bg-[#060608] hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white disabled:pointer-events-none disabled:opacity-0"
    >
      {children}
    </button>
  );
}
