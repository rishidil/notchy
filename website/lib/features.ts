import {
  AudioLines,
  Bell,
  Bluetooth,
  CalendarDays,
  CloudSun,
  Cpu,
  Hourglass,
  House,
  Inbox,
  ListTodo,
  Mic,
  MicVocal,
  Sunrise,
  Wand2,
  Sparkle,
  Sparkles,
  SunMedium,
  Timer,
  type LucideIcon,
} from "lucide-react";

export type FeatureCategory = "ai" | "everyday" | "music" | "mac";

/** Filter chips above the feature tiles, in order. */
export const CATEGORIES: { id: FeatureCategory; name: string }[] = [
  { id: "ai", name: "AI" },
  { id: "everyday", name: "Everyday" },
  { id: "music", name: "Music" },
  { id: "mac", name: "Your Mac" },
];

export type Feature = {
  id: string;
  name: string;
  /** Group used by the category filter on the landing page. */
  category: FeatureCategory;
  /** File name inside /public/screenshots */
  screenshot: string;
  /** Screenshot height in pixels (all are 1560 wide, 2x). */
  shotHeight: number;
  /**
   * Horizontal centre of the part of the screenshot to show in its tile (0 = left edge, 1 = right edge).
   * Tiles show the screenshot at the size it really appears on a Mac, so the text stays readable.
   */
  focus: number;
  icon: LucideIcon;
  /** Accent color from the logo palette */
  color: string;
  tagline: string;
  description: string;
  points: string[];
};

const cyan = "#59d9ff";
const indigo = "#5c6bff";
const violet = "#bf59ff";
const pink = "#ff619e";
const orange = "#ffa84d";

export const FEATURES: Feature[] = [
  {
    id: "claude",
    category: "ai",
    name: "AI",
    screenshot: "claude.webp",
    shotHeight: 708,
    focus: 0.3,
    icon: Sparkle,
    color: "#d97757",
    tagline: "Ask anything, from the top of your screen.",
    description:
      "Quick questions are answered free and privately by Apple's on-device model. Files and harder questions go to Claude, through T3 Code on your own plan or with an API key.",
    points: [
      "Free on-device answers (macOS 26 + Apple Intelligence)",
      "Claude on your plan through T3 Code, or with an API key",
      "Drop images, PDFs, code or folders on Ask AI",
      "Live activity and a pop-up when the answer's ready",
    ],
  },
  {
    id: "actions",
    category: "ai",
    name: "AI Actions",
    screenshot: "action.webp",
    shotHeight: 708,
    focus: 0.33,
    icon: Wand2,
    color: "#d97757",
    tagline: "Don't just ask. Get it done.",
    description:
      "Ask the AI to set a timer, start a focus session, add a to-do, put something on your calendar or switch on Dark Mode, and it happens, with Undo.",
    points: [
      "Timers, Pomodoro, to-dos, calendar events, Dark Mode, Keep Awake",
      "Checks your agenda, list and weather",
      "Undo on everything, or ask-first mode",
    ],
  },
  {
    id: "voice",
    category: "ai",
    name: "Voice",
    screenshot: "voice.webp",
    shotHeight: 520,
    focus: 0.5,
    icon: Mic,
    color: "#ff619e",
    tagline: "Hold a key. Say it. Done.",
    description:
      "Hold Right ⌘ anywhere, say your question or what you want done, and let go. Speech is turned into text on your Mac.",
    points: ["Hold-to-talk from any app", "Words appear in the notch as you speak", "Mic only on while you hold the key"],
  },
  {
    id: "brief",
    category: "ai",
    name: "Daily Brief",
    screenshot: "brief.webp",
    shotHeight: 728,
    focus: 0.3,
    icon: Sunrise,
    color: "#ffa84d",
    tagline: "Your morning, in one glance.",
    description:
      "The first time you open the notch each morning: meetings with Join buttons, the weather, your to-dos, what your agents did overnight and what you missed.",
    points: ["Meetings, weather, to-dos and timers", "Overnight agents and missed notifications", "Summarized on your Mac"],
  },
  {
    id: "home",
    category: "everyday",
    name: "Home",
    screenshot: "home.webp",
    shotHeight: 528,
    focus: 0.24,
    icon: House,
    color: pink,
    tagline: "Everything you reach for, one hover away.",
    description:
      "Now playing with controls tinted to the album art, plus volume and brightness sliders, quick toggles and your favorite apps.",
    points: [
      "Album-art tinted play, pause, skip and seek",
      "Volume & brightness sliders",
      "Dark Mode, Keep Awake (Amphetamine), Mute, Screenshot",
      "App shelf for one-click launching",
    ],
  },
  {
    id: "agents",
    category: "ai",
    name: "Agents",
    screenshot: "agents.webp",
    shotHeight: 528,
    focus: 0.3,
    icon: Sparkles,
    color: violet,
    tagline: "Your AI agents, one glance away.",
    description:
      "See your T3 Code agents, prompt them and start new ones from the notch, and approve their actions or answer their questions without switching apps.",
    points: ["Approve, decline or answer right in the notch", "Live activity while agents run", "Reply or start a thread from the notch"],
  },
  {
    id: "music-live",
    category: "music",
    name: "Live Activity",
    screenshot: "music-live.webp",
    shotHeight: 520,
    focus: 0.5,
    icon: AudioLines,
    color: violet,
    tagline: "Now playing, even when it's closed.",
    description:
      "The collapsed notch grows just enough to show artwork and a live equalizer, so you always know what's on.",
    points: [
      "Artwork and animated equalizer around the notch",
      "Hover to expand into full controls",
      "Timers, charging and meetings get live activities too",
    ],
  },
  {
    id: "calendar",
    category: "everyday",
    name: "Calendar",
    screenshot: "calendar.webp",
    shotHeight: 528,
    focus: 0.4,
    icon: CalendarDays,
    color: indigo,
    tagline: "Never be late to a call again.",
    description:
      "Today and tomorrow at a glance, with a one-click Join button for Google Meet, Zoom and Teams links.",
    points: [
      "Today / tomorrow agenda",
      "Google Calendar through your macOS accounts",
      "One-click Join for Meet, Zoom and Teams",
    ],
  },
  {
    id: "timer",
    category: "everyday",
    name: "Timer & Pomodoro",
    screenshot: "timer.webp",
    shotHeight: 528,
    focus: 0.28,
    icon: Timer,
    color: orange,
    tagline: "Focus, with the clock in plain sight.",
    description:
      "Start a preset or a custom timer, or run focus/break Pomodoro cycles that count down right in the notch.",
    points: [
      "Presets and custom durations",
      "Pomodoro focus / break cycles",
      "Live countdown in the collapsed notch, chime when done",
    ],
  },
  {
    id: "weather",
    category: "everyday",
    name: "Weather",
    screenshot: "weather.webp",
    shotHeight: 528,
    focus: 0.27,
    icon: CloudSun,
    color: cyan,
    tagline: "Know before you go.",
    description:
      "Current conditions plus hourly and daily forecasts, powered by Open-Meteo. No account or API key needed.",
    points: [
      "Current conditions",
      "Hourly & daily forecast",
      "Open-Meteo — no sign-up",
    ],
  },
  {
    id: "todo",
    category: "everyday",
    name: "To-Do",
    screenshot: "todo.webp",
    shotHeight: 528,
    focus: 0.3,
    icon: ListTodo,
    color: pink,
    tagline: "Capture it before it slips away.",
    description:
      "A lightweight task list that lives in the notch — jot something down and check it off without switching apps.",
    points: ["Add tasks in a second", "Check off right in the notch", "Stays on your Mac"],
  },
  {
    id: "lyrics",
    category: "music",
    name: "Live Lyrics",
    screenshot: "lyrics.webp",
    shotHeight: 528,
    focus: 0.4,
    icon: MicVocal,
    color: violet,
    tagline: "Sing along, line by line.",
    description:
      "Time-synced lyrics for whatever's playing in Spotify or Apple Music, scrolling along with the song.",
    points: ["Synced to playback", "Spotify & Apple Music", "Lyrics from LRCLIB"],
  },
  {
    id: "bluetooth",
    category: "mac",
    name: "Bluetooth",
    screenshot: "bluetooth.webp",
    shotHeight: 528,
    focus: 0.3,
    icon: Bluetooth,
    color: indigo,
    tagline: "Your devices and their batteries.",
    description:
      "See connected AirPods, keyboards and mice with battery levels, and connect or disconnect in a click.",
    points: ["Battery levels for AirPods & accessories", "Connect / disconnect quickly", "Keyboards, mice and more"],
  },
  {
    id: "system",
    category: "mac",
    name: "System Monitor",
    screenshot: "system.webp",
    shotHeight: 528,
    focus: 0.35,
    icon: Cpu,
    color: cyan,
    tagline: "Your Mac's vitals at a glance.",
    description: "CPU, memory, network, disk and battery stats, without opening Activity Monitor.",
    points: ["CPU & memory", "Network & disk", "Battery level & thermal state"],
  },
  {
    id: "screentime",
    category: "mac",
    name: "Screen Time",
    screenshot: "screentime.webp",
    shotHeight: 528,
    focus: 0.3,
    icon: Hourglass,
    color: orange,
    tagline: "Where did the day go?",
    description:
      "Today's usage and your top apps, tracked privately on-device. Nothing is ever uploaded.",
    points: ["Today's total usage", "Top apps", "Tracked privately on your Mac"],
  },
  {
    id: "notifications",
    category: "everyday",
    name: "Notifications",
    screenshot: "notifications.webp",
    shotHeight: 528,
    focus: 0.3,
    icon: Bell,
    color: pink,
    tagline: "Previews that pop out of the notch.",
    description:
      "New notifications slide out of the notch, and recent ones stay in a history you can scroll back through.",
    points: ["Previews from the notch", "Recent history", "Right-click to mute an app"],
  },
  {
    id: "drop",
    category: "mac",
    name: "Drop Actions",
    screenshot: "drop.webp",
    shotHeight: 528,
    focus: 0.25,
    icon: Inbox,
    color: violet,
    tagline: "Drag. Drop. Done.",
    description:
      "Drag files onto the notch to ask AI about them, shelve them for later, AirDrop them, compress them or copy their path.",
    points: ["Ask AI about any file", "File shelf — drag out anywhere later", "AirDrop, compress or copy path"],
  },
  {
    id: "hud",
    category: "mac",
    name: "Volume & Brightness",
    screenshot: "hud.webp",
    shotHeight: 520,
    focus: 0.5,
    icon: SunMedium,
    color: cyan,
    tagline: "A HUD that fits the hardware.",
    description:
      "Volume and brightness bars pop out of the notch, optionally replacing the system HUD entirely.",
    points: ["Pops out of the notch", "Replaces the system HUD (optional)", "Works with media keys"],
  },
];
