"use client";

import { useEffect, useRef, useState } from "react";
import { Pause, Play } from "lucide-react";
import { asset } from "@/lib/site";
import { cn } from "@/lib/utils";

/** Every clip is rendered at 2560 × 1152 (`<name>-hd.*`) and 1280 × 576 (`<name>.*`) by website/scripts/make-clips.sh. */
export const CLIP_WIDTH = 1280;
export const CLIP_HEIGHT = 576;

// Retina screens wider than a phone get the 2560 px clip: AV1 where the browser plays it, H.264 otherwise. Phones and
// standard-resolution screens get the 1280 px H.264 clip (sharp at their size, a quarter of the download).
const HD = "(min-width: 640px) and (min-resolution: 1.5dppx)";
const AV1 = 'video/mp4; codecs="av01.0.12M.08"';
const H264_HD = 'video/mp4; codecs="avc1.640033"';
// The box is at most 1024 px wide (max-w-5xl); on phones it's the screen width.
const SIZES = "(min-width: 1088px) 1024px, 100vw";

/**
 * A short looping clip of the real app (rendered from website/clips with HyperFrames).
 * Shows its poster first (1280 or 2560 px, whichever the screen needs). The video downloads only when the clip is
 * on screen and `active` (the showcase passes false for the boxes you've scrolled past), plays from the start, and
 * pauses when it leaves. With reduced motion it waits for the play button.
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
  // Nothing downloads until the clip should play for the first time (then the browser picks one of the sources).
  const load = shouldPlay || played;

  useEffect(() => {
    const v = video.current;
    if (!v) return;
    // play() also starts the download (preload is "none"). The sources render in the same commit as shouldPlay.
    if (shouldPlay) v.play().catch(() => {});
    else if (!v.paused) v.pause();
  }, [shouldPlay]);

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
      {/* Poster underneath: an <img> loads lazily and picks its size, a <video poster> would not. */}
      {/* eslint-disable-next-line @next/next/no-img-element -- static export: next/image can't make a srcset here */}
      <img
        src={asset(`/clips/${name}.webp`)}
        srcSet={`${asset(`/clips/${name}.webp`)} 1280w, ${asset(`/clips/${name}-hd.webp`)} 2560w`}
        sizes={SIZES}
        alt=""
        width={CLIP_WIDTH}
        height={CLIP_HEIGHT}
        loading={eager ? "eager" : "lazy"}
        decoding="async"
        fetchPriority={eager ? "high" : undefined}
        className="absolute inset-0 h-full w-full object-cover"
      />
      <video
        ref={video}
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
      >
        {load ? (
          <>
            <source media={HD} type={AV1} src={asset(`/clips/${name}-hd.av1.mp4`)} />
            <source media={HD} type={H264_HD} src={asset(`/clips/${name}-hd.mp4`)} />
            <source type="video/mp4" src={asset(`/clips/${name}.mp4`)} />
          </>
        ) : null}
      </video>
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
