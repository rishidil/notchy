export const BASE_PATH = process.env.NEXT_PUBLIC_BASE_PATH ?? "";

/** Prefix a path in /public with the GitHub Pages base path. */
export function asset(path: string): string {
  return `${BASE_PATH}${path.startsWith("/") ? path : `/${path}`}`;
}

export const SITE = {
  name: "Notchy",
  url: "https://rishidil.github.io/notchy/",
  /** Search results and link previews: under 160 characters. */
  description:
    "Turn your MacBook notch into an AI notch. Ask anything, answer your coding agents, and control music, your calendar and your Mac. Free and open source.",
  /** Link-preview image (1200 × 630, made from demo-mode frames: sample data only). */
  shareImage: "https://rishidil.github.io/notchy/og.png",
  shareImageAlt: "Notchy: the AI notch for your Mac, open to Home with music, the next meeting and quick switches.",
  /** The line under the hero headline. */
  tagline:
    "Ask AI, answer your coding agents and control music, your calendar and your Mac, right from the notch. Free and open source.",
  downloadUrl:
    "https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg",
  githubUrl: "https://github.com/rishidil/notchy",
  releasesUrl: "https://github.com/rishidil/notchy/releases",
  licenseUrl: "https://github.com/rishidil/notchy/blob/main/LICENSE",
  requirements: "Requires macOS 14+ · Apple silicon",
  buildCommand:
    "git clone https://github.com/rishidil/notchy.git && cd notchy && ./build.sh install",
} as const;
