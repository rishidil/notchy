// Every feature on the landing page, in showcase order. Each one has a clip in /public/clips (see website/WEBSITE.md
// before adding one: a new feature usually belongs inside an existing entry, not a new one).

export type FeatureCategory = "ai" | "everyday" | "mac";

/** The category tabs at the top of the showcase, in order. */
export const CATEGORIES: { id: FeatureCategory; name: string }[] = [
  { id: "ai", name: "AI" },
  { id: "everyday", name: "Everyday" },
  { id: "mac", name: "Your Mac" },
];

export type Feature = {
  id: string;
  /** Short name on the feature tab. */
  name: string;
  category: FeatureCategory;
  /** Headline under the clip: the benefit, at most 8 words. */
  tagline: string;
  /** One or two plain sentences: what it does and how you use it. */
  description: string;
  /** Optional requirement or setup step, in the UI's own words. */
  note?: string;
  /** Clip name in /public/clips (made by website/scripts/make-clips.sh from website/clips/stories.mjs). */
  clip: string;
  /** What the clip shows, for screen readers. */
  alt: string;
};

export const FEATURES: Feature[] = [
  // AI
  {
    id: "ai",
    name: "Ask AI",
    category: "ai",
    tagline: "Ask anything, from the top of your screen.",
    description:
      "Quick questions are answered free on your Mac. Files and harder ones go to Claude. Close the notch and it pops up when the answer is ready.",
    note: "Free answers need macOS 26 with Apple Intelligence. Claude works through the Claude Code you already have (switch it on in Settings → Connections → AI), T3 Code or your own API key.",
    clip: "claude",
    alt: "Claude works on a question while the notch is closed, pops up when it's done, and opens to the answer.",
  },
  {
    id: "actions",
    name: "Actions",
    category: "ai",
    tagline: "Don't just ask. Get it done.",
    description:
      "Ask for a timer, a to-do, a calendar event or Dark Mode and it happens, with Undo. Some actions, like adding to your calendar, wait for you to confirm.",
    clip: "actions",
    alt: "The AI starts a timer and asks before adding lunch to the calendar; Confirm is clicked.",
  },
  {
    id: "voice",
    name: "Voice",
    category: "ai",
    tagline: "Hold a key. Say it. Done.",
    description:
      "Hold Right ⌘ anywhere, say your question or what you want done, and let go. Your words are turned into text on your Mac.",
    clip: "voice",
    alt: "Holding Right ⌘ while the notch shows the question being spoken.",
  },
  {
    id: "brief",
    name: "Daily brief",
    category: "ai",
    tagline: "Your morning, in one glance.",
    description:
      "The first time you open the notch each morning: meetings with Join buttons, the weather, your to-dos and what your agents did overnight.",
    clip: "brief",
    alt: "The notch opens to a good morning card with meetings, weather, to-dos and agents.",
  },
  {
    id: "agents",
    name: "Agents",
    category: "ai",
    tagline: "Answer your coding agents without switching apps.",
    description:
      "See your T3 Code agents at work, helpers included. When one needs you, the notch turns orange: approve its command or answer its question right there.",
    note: "Needs T3 Code. Turn it on in Settings → Tabs → Agents (T3 Code).",
    clip: "agents",
    alt: "An agent asks for approval in the notch; it's opened and approved, and the agents keep working.",
  },

  // Everyday
  {
    id: "home",
    name: "Home",
    category: "everyday",
    tagline: "Everything you reach for, one hover away.",
    description:
      "Music controls, volume and brightness sliders, your next meeting, labelled switches like Dark Mode and Keep Awake, your favorite apps, and one shortcut button you choose: ask AI, start a focus timer, add a to-do and more. Click Edit on Home to pick its tiles, their size and their order.",
    clip: "home",
    note: "Build your own Home in Settings → Home: drag in tiles like weather, timer, to-dos, agents or battery, choose Small, Medium, Large, Wide or Tall (each size shows a little more), pick which switches and apps go in their rows, then click Save. Small tiles are one click, and tiles with nothing to show leave Home instead of showing an empty card. Keep a few layouts, like Work and School: add them with Layouts at the top of Settings → Home, and let a Focus switch them in System Settings → Focus → Add Filter → Notchy, or use the Set Notchy Home layout action in Shortcuts. The preview shows Home the way your notch will, and lists tiles that are hidden right now because they have nothing to show. Want less? Choose a Medium or Small notch in Settings → Notch size, then tick the live activities and tabs you want. Choose a shortcut in Settings → Features → Home → Shortcut button. On PROLED MacBooks, music stays in Apple’s Dynamic Island. In Settings → Features, use Show Notchy in the menu bar to hide the laptop icon or Dynamic Island → Automatic to reset detection (macOS 27 or later). For bigger, easier-to-click tabs on any Mac, choose Large in Settings → Features → Notch → Tab buttons (Large notch).",
    alt: "Hovering the notch opens Home: music controls, the next meeting, quick toggles and apps.",
  },
  {
    id: "music",
    name: "Music & lyrics",
    category: "everyday",
    tagline: "Now playing, even when it's closed.",
    description:
      "Album art and a live equalizer sit beside the notch while music plays. Open it for time-synced lyrics from Spotify or Apple Music. (On Macs with Apple’s Dynamic Island, Notchy leaves out the album art and equalizer, and Apple’s island shows the music.)",
    clip: "music",
    alt: "The music live activity opens to Home, then to lyrics scrolling with the song.",
  },
  {
    id: "calendar",
    name: "Calendar & weather",
    category: "everyday",
    tagline: "Know what's next, and what to wear.",
    description:
      "Flip through days, weeks and months with a one-click Join for Meet, Zoom and Teams, plus hourly and daily forecasts for where you are or a city you choose. No account needed.",
    note: "Pick a city in Settings → Features → Weather → Location → Choose a city.",
    clip: "calendar",
    alt: "Today's meetings with Join buttons, the calendar switching to week and month, then the weather tab with the hourly forecast.",
  },
  {
    id: "timer",
    name: "Timer & focus",
    category: "everyday",
    tagline: "Focus, with the clock in plain sight.",
    description: "Start a timer or a Pomodoro focus session. Close the notch and it keeps counting down beside it.",
    note: "On PROLED MacBooks with macOS 27.3 or later, builds with Live Activities can count down inside Apple’s Dynamic Island. Notchy hides its own copy while it’s there, and shows it again if you dismiss it. Open the activity to return to Timer.",
    clip: "timer",
    alt: "A focus session counting down; the notch closes and the time stays visible beside it.",
  },
  {
    id: "sports",
    name: "Sports",
    category: "everyday",
    tagline: "Your team's score, always in sight.",
    description:
      "Follow your teams and the score sits on one line in the notch while they play, with a short pop-up when they score. Open it for today's games. No account needed.",
    note: "Choose teams in Settings → Features → Sports. NFL, NBA, MLB, NHL, college sports, soccer, Formula 1 and cricket.",
    clip: "sports",
    alt: "The notch shows a live hockey score on one line, then opens to today's games: one live, one coming up, two finished.",
  },
  {
    id: "todo",
    name: "To-do",
    category: "everyday",
    tagline: "Capture it before it slips away.",
    description: "A small task list in the notch. Flag what matters most, check it off, and keep it in sync with Google Tasks.",
    note: "In builds with Google Tasks turned on, connect in Settings → Connections → Google Tasks. Priorities stay on your Mac.",
    clip: "todo",
    alt: "The to-do list: tasks with priority flags, high priority first, and one being checked off.",
  },

  // Your Mac
  {
    id: "notifications",
    name: "Notifications",
    category: "mac",
    tagline: "Previews that pop out of the notch.",
    description:
      "New notifications slide out of the notch without getting in your way: move up past one and the notch opens. Recent ones stay in a list you can scroll back through.",
    clip: "notifications",
    alt: "A message pops out of the notch, then the notification list opens.",
  },
  {
    id: "bluetooth",
    name: "Bluetooth",
    category: "mac",
    tagline: "Your devices and their batteries.",
    description:
      "See when your AirPods connect, check every device's battery, and connect or disconnect in a click.",
    note: "The first time, press Allow Bluetooth in the Bluetooth tab (or Allow All in Settings → Permissions).",
    clip: "bluetooth",
    alt: "AirPods connect with a pop-up, then the Bluetooth tab shows each device's battery.",
  },
  {
    id: "system",
    name: "System & volume",
    category: "mac",
    tagline: "Your Mac's vitals, and a volume bar that fits.",
    description:
      "CPU, memory, network, disk and battery at a glance. Volume and brightness pop out of the notch when you change them (on Macs with Apple’s Dynamic Island, Apple’s island shows those), and a low battery pops up at 20% and 10% with a click to turn on Low Power Mode.",
    clip: "system",
    note: "Battery reminders are on by default; switch them off in Settings → Features → Battery reminders.",
    alt: "Volume and brightness bars pop out of the notch, a low-battery reminder offers Low Power Mode, then the system tab shows CPU, memory, network and disk.",
  },
  {
    id: "screentime",
    name: "Screen time",
    category: "mac",
    tagline: "Where did the day go?",
    description: "Today's usage and your top apps, tracked privately on your Mac. Nothing is ever uploaded.",
    clip: "screentime",
    alt: "The screen time tab: hours today, a week of bars and the top apps.",
  },
  {
    id: "drop",
    name: "Drop files",
    category: "mac",
    tagline: "Drag. Drop. Done.",
    description:
      "Drag files onto the notch to ask AI about them, keep them on a shelf, AirDrop, compress or email them, or copy their path.",
    clip: "drop",
    alt: "A PDF is dragged onto the notch, over Ask AI, and dropped on AirDrop.",
  },
];
