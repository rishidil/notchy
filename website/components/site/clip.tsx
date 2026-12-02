"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import { Pause, Play } from "lucide-react";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/**
 * A short looping clip of the real app (rendered from website/clips with HyperFrames).
 * Shows a lazy poster image first; the video only downloads once the clip scrolls into view, plays while it's
 * on screen, and pauses when it leaves. People who prefer reduced motion (even if they turn it on later) see the
 * poster and can press play.
 */
export function Clip({
  name,
  alt,
  width,
  height,
  className,
}: {
  name: string;
  alt: string;
  width: number;
  height: number;
  className?: string;
}) {
  const figure = useRef<HTMLElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const [src, setSrc] = useState<string>();
  const [playing, setPlaying] = useState(false);
  // Paused by the viewer: don't restart on scroll.
  const held = useRef(false);
  // Reduced motion: no autoplay, but the viewer can still press play.
  const still = useRef(false);
  // The viewer pressed play: keep playing on screen even with reduced motion.
  const chosen = useRef(false);
  // Actually on screen (not just near it).
  const visible = useRef(false);
  const autoplay = () => {
    const v = video.current;
    if (v && v.src && visible.current && !held.current && (chosen.current || !still.current)) v.play().catch(() => {});
  };

  useEffect(() => {
    const el = figure.current;
    if (!el) return;
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    still.current = motion.matches;
    const onMotion = (e: MediaQueryListEvent) => {
      still.current = e.matches;
      if (e.matches && !chosen.current) video.current?.pause();
    };
    motion.addEventListener("change", onMotion);
    // Start downloading a little before the clip scrolls into view...
    const near = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) setSrc(asset(`/clips/${name}.mp4`));
      },
      { rootMargin: "200px 0px" }
    );
    // ...but only play while it's really on screen.
    const onScreen = new IntersectionObserver(
      ([entry]) => {
        visible.current = entry.isIntersecting;
        if (entry.isIntersecting) autoplay();
        else if (video.current && !video.current.paused) video.current.pause();
      },
      { threshold: 0.25 }
    );
    near.observe(el);
    onScreen.observe(el);
    return () => {
      motion.removeEventListener("change", onMotion);
      near.disconnect();
      onScreen.disconnect();
    };
  }, [name]);

  // First load: start once the source is attached (if it's on screen).
  useEffect(() => {
    if (src) autoplay();
  }, [src]);

  const toggle = () => {
    const v = video.current;
    if (!v) return;
    if (v.paused) {
      held.current = false;
      chosen.current = true;
      if (!src) setSrc(asset(`/clips/${name}.mp4`));
      else v.play().catch(() => {});
    } else {
      held.current = true;
      chosen.current = false;
      v.pause();
    }
  };

  return (
    <figure
      ref={figure}
      className={cn(
        "relative overflow-hidden rounded-2xl border border-white/10 bg-[#0b0b10] shadow-[0_30px_80px_-30px_rgb(0_0_0/0.9)] ring-1 ring-black/40 sm:rounded-3xl",
        className
      )}
      style={{ aspectRatio: `${width} / ${height}` }}
    >
      {/* Lazy poster underneath: a <video poster> would download right away and slow the first paint. */}
      <Image
        src={asset(`/clips/${name}.webp`)}
        alt=""
        width={width}
        height={height}
        loading="lazy"
        className="absolute inset-0 h-full w-full object-cover"
      />
      <video
        ref={video}
        src={src}
        width={width}
        height={height}
        muted
        loop
        playsInline
        preload="none"
        aria-label={alt}
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        className="absolute inset-0 h-full w-full object-cover"
      />
      <button
        type="button"
        onClick={toggle}
        aria-label={playing ? "Pause clip" : "Play clip"}
        className="absolute right-3 bottom-3 flex size-8 items-center justify-center rounded-full bg-black/55 text-white/80 ring-1 ring-white/15 backdrop-blur transition hover:bg-black/75 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
      >
        {playing ? <Pause className="size-3.5" fill="currentColor" /> : <Play className="size-3.5 translate-x-px" fill="currentColor" />}
      </button>
      <div className="pointer-events-none absolute inset-0 rounded-[inherit] ring-1 ring-inset ring-white/5" />
    </figure>
  );
}
