"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import { Pause, Play } from "lucide-react";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/**
 * A short looping clip of the real app (rendered from website/clips with HyperFrames).
 * Shows a lazy poster image first; the video only downloads once the clip scrolls into view, plays while it's
 * on screen, and pauses when it leaves. People who prefer reduced motion see the poster and can press play.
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
  // Paused by the viewer (or by reduced motion): don't restart on scroll.
  const held = useRef(false);

  useEffect(() => {
    const el = figure.current;
    if (!el) return;
    held.current = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const io = new IntersectionObserver(
      ([entry]) => {
        const v = video.current;
        if (entry.isIntersecting) {
          setSrc(asset(`/clips/${name}.mp4`));
          if (v && v.src && !held.current) v.play().catch(() => {});
        } else if (v && !v.paused) {
          v.pause();
        }
      },
      { rootMargin: "200px 0px", threshold: 0.25 }
    );
    io.observe(el);
    return () => io.disconnect();
  }, [name]);

  // First load: start once the source is attached.
  useEffect(() => {
    if (src && !held.current) video.current?.play().catch(() => {});
  }, [src]);

  const toggle = () => {
    const v = video.current;
    if (!v) return;
    if (v.paused) {
      held.current = false;
      if (!src) setSrc(asset(`/clips/${name}.mp4`));
      else v.play().catch(() => {});
    } else {
      held.current = true;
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
