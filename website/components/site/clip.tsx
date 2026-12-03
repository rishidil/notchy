"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import { Pause, Play } from "lucide-react";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/** Every clip is rendered at this size (website/clips → public/clips). */
export const CLIP_WIDTH = 1280;
export const CLIP_HEIGHT = 576;

/**
 * A short looping clip of the real app (rendered from website/clips with HyperFrames).
 * Shows its poster first. The video downloads only when the clip is on screen and `active` (the showcase passes
 * false for the boxes you've scrolled past), plays from the start, and pauses when it leaves. With reduced motion
 * it waits for the play button.
 */
export function Clip({
  name,
  alt,
  active = true,
  eager = false,
  className,
}: {
  name: string;
  alt: string;
  active?: boolean;
  /** Load the poster right away (the hero). */
  eager?: boolean;
  className?: string;
}) {
  const figure = useRef<HTMLElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const [inView, setInView] = useState(false);
  const [played, setPlayed] = useState(false);
  const [playing, setPlaying] = useState(false);
  // Paused by the viewer, or reduced motion is on: don't start on its own.
  const [held, setHeld] = useState(false);

  useEffect(() => {
    const el = figure.current;
    if (!el) return;
    let first = true;
    const io = new IntersectionObserver(
      ([e]) => {
        if (first && e.isIntersecting) {
          first = false;
          if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) setHeld(true);
        }
        setInView(e.isIntersecting);
      },
      { threshold: 0.35 }
    );
    io.observe(el);
    return () => io.disconnect();
  }, []);

  const shouldPlay = inView && active && !held;
  // Nothing downloads until the clip should play for the first time.
  const src = shouldPlay || played ? asset(`/clips/${name}.mp4`) : undefined;

  useEffect(() => {
    const v = video.current;
    if (!v) return;
    // play() also starts the download (preload is "none").
    if (shouldPlay && src) v.play().catch(() => {});
    else if (!v.paused) v.pause();
  }, [shouldPlay, src]);

  // A box you come back to starts its story from the beginning.
  useEffect(() => {
    if (!active && video.current) video.current.currentTime = 0;
  }, [active]);

  const toggle = () => {
    setHeld(playing);
    if (playing) video.current?.pause();
    else video.current?.play().catch(() => {});
  };

  return (
    <figure
      ref={figure}
      className={cn(
        "relative aspect-[20/9] overflow-hidden rounded-2xl border border-white/10 bg-[#0b0b10] sm:rounded-3xl",
        className
      )}
    >
      {/* Poster underneath: an <Image> loads lazily, a <video poster> would not. */}
      <Image
        src={asset(`/clips/${name}.webp`)}
        alt=""
        width={CLIP_WIDTH}
        height={CLIP_HEIGHT}
        loading={eager ? "eager" : "lazy"}
        fetchPriority={eager ? "high" : undefined}
        className="absolute inset-0 h-full w-full object-cover"
      />
      <video
        ref={video}
        src={src}
        width={CLIP_WIDTH}
        height={CLIP_HEIGHT}
        muted
        loop
        playsInline
        preload="none"
        aria-label={alt}
        onCanPlay={(e) => shouldPlay && e.currentTarget.play().catch(() => {})}
        onPlay={() => {
          setPlaying(true);
          setPlayed(true);
        }}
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
