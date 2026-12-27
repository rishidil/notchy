// What each website clip shows. `node build.mjs` turns every story into a HyperFrames composition (<id>.html).
//
// Coordinates are in "world" units: the notch frames are 1560 × 840 (half a point each, the same as the website
// screenshots) and the screen's top edge is y = 0. The output video is 1600 × 720; the camera zooms and pans over
// the world, so a clip can show just the part of the notch that matters.
//
// Steps (times in seconds):
//   { at, show: "frame" }            switch to another frame of the app (it grows out of the notch)
//   { at, move: [x, y], d }          glide the cursor
//   { at, click: true }              click where the cursor is
//   { at, cam: [x, y, zoom], d }     point the camera at (x, y); zoom 1.03 shows the whole width
//   { at, key: "down" | "up" }       the Right ⌘ keycap (hold to talk)
//   { at, drag: true | false }       a file follows the cursor (drag and drop)
//   poster: seconds                  the still shown before the clip plays (default: halfway)
//
// The open panel spans x 140–1420 and the tab bar sits at y 40. Every story matches today's frames; when the panel
// changes, check each story's coordinates against fresh frames before re-rendering it.
//
// Zoom only into areas that fit whole (a card row, a button group, one half of a panel), so text is never cut off.

export const FULL = 1.03; // whole width of the notch frame
export const TOP = 1.9; // close-up of a collapsed notch

// Common spots.
const notch = [780, 30]; // the collapsed notch, to hover it
const away = [1300, 640]; // somewhere off the island, so it closes
const tab = { home: 209, ai: 263, calendar: 317, timer: 371, weather: 425, todo: 479, lyrics: 534, agents: 588,
  bluetooth: 1006, system: 1060, screenTime: 1113, notifications: 1167 };
const tabY = 40;

/** Hover the collapsed notch at `at` and open it into `frame`. */
const open = (at, frame) => [
  { at, move: notch, d: 0.8 },
  { at: at + 0.85, show: frame },
];

export const STORIES = [
  // The hero: music playing, hover to open, jump to AI, read the answer, close.
  {
    id: "hero",
    poster: 2.6,
    duration: 11,
    frames: ["music-live", "home", "claude"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(0.6, "home"),
      { at: 1.45, cam: [780, 0, FULL], d: 0.8 },
      { at: 2.4, move: [475, 246], d: 0.8 },
      { at: 3.3, move: [tab.ai, tabY], d: 0.9 },
      { at: 4.3, click: true },
      { at: 4.45, show: "claude" },
      { at: 5.1, cam: [780, 260, 1.15], d: 1.0 },
      { at: 5.3, move: [980, 330], d: 1.2 },
      { at: 8.0, cam: [780, 0, FULL], d: 0.8 },
      { at: 8.4, move: away, d: 0.9 },
      { at: 9.3, show: "music-live" },
      { at: 9.4, cam: [780, 0, TOP], d: 0.9 },
    ],
  },

  // AI
  {
    id: "claude",
    poster: 5.5,
    duration: 8,
    frames: ["claude-live", "claude-done", "claude"],
    cursor: [380, 600],
    cam: [780, 0, TOP],
    steps: [
      { at: 0.3, move: [300, 420], d: 1.4 },
      { at: 1.8, show: "claude-done" },
      { at: 2.5, move: [780, 108], d: 0.8 },
      { at: 3.4, click: true },
      { at: 3.55, show: "claude" },
      { at: 3.6, cam: [780, 0, FULL], d: 0.7 },
      { at: 4.4, cam: [780, 270, 1.15], d: 1.0 },
      { at: 4.6, move: [960, 330], d: 1.2 },
      { at: 6.8, move: [1080, 300], d: 0.9 },
    ],
  },
  {
    id: "actions",
    poster: 4.4,
    duration: 8,
    frames: ["action"],
    cursor: [1300, 560],
    cam: [780, 0, FULL],
    steps: [
      { at: 0.6, cam: [780, 290, 1.2], d: 1.0 },
      { at: 0.8, move: [700, 250], d: 1.0 },
      { at: 2.2, move: [1162, 360], d: 1.1 }, // Confirm
      { at: 3.8, click: true },
      { at: 4.8, cam: [780, 0, FULL], d: 1.0 },
      { at: 5.0, move: [1250, 560], d: 1.2 },
    ],
  },
  {
    id: "voice",
    poster: 3.5,
    duration: 8,
    frames: ["music-live", "voice"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      { at: 0.8, key: "down" },
      { at: 1.1, show: "voice" },
      { at: 5.4, key: "up" },
      { at: 5.8, show: "music-live" },
    ],
  },
  {
    id: "brief",
    poster: 3.0,
    duration: 8,
    frames: ["music-live", "brief"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(0.6, "brief"),
      { at: 1.5, cam: [780, 340, 1.06], d: 0.9 },
      { at: 2.6, move: [400, 160], d: 0.9 },
      { at: 3.8, move: [900, 160], d: 1.2 },
      { at: 5.4, move: [1240, 160], d: 0.9 },
      { at: 6.6, cam: [780, 0, FULL], d: 0.9 },
    ],
  },
  {
    id: "agents",
    poster: 4.0,
    duration: 8,
    frames: ["agents-live", "approval-live", "approval"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      { at: 1.0, show: "approval-live" },
      ...open(1.7, "approval"),
      { at: 2.6, cam: [1100, 200, 1.84], d: 0.8 },
      { at: 3.3, move: [783, 280], d: 0.8 }, // Approve
      { at: 4.3, click: true },
      { at: 4.6, move: away, d: 0.8 },
      { at: 4.8, show: "agents-live" },
      { at: 4.9, cam: [780, 0, TOP], d: 0.8 },
    ],
  },

  // Everyday
  {
    id: "home",
    poster: 2.6,
    duration: 8,
    frames: ["music-live", "home"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(0.5, "home"),
      { at: 1.4, cam: [392, 260, 2.04], d: 0.9 },
      { at: 1.6, move: [475, 246], d: 0.9 },
      { at: 2.7, move: [677, 357], d: 0.7 },
      { at: 3.4, cam: [1168, 260, 2.04], d: 1.2 },
      { at: 3.5, move: [1229, 260], d: 1.1 },
      { at: 5.0, move: [925, 372], d: 0.8 },
      { at: 6.3, cam: [780, 0, FULL], d: 0.9 },
    ],
  },
  {
    id: "music",
    poster: 5.0,
    duration: 8,
    frames: ["music-live", "home", "lyrics"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(1.0, "home"),
      { at: 1.9, cam: [780, 0, FULL], d: 0.7 },
      { at: 2.4, move: [tab.lyrics, tabY], d: 0.9 },
      { at: 3.4, click: true },
      { at: 3.55, show: "lyrics" },
      { at: 3.8, cam: [600, 200, 1.45], d: 1.0 },
      { at: 4.0, move: [1060, 330], d: 1.2 },
    ],
  },
  {
    id: "calendar",
    poster: 5.2,
    duration: 12,
    frames: ["calendar", "calendar-week", "calendar-month", "weather"],
    cursor: [1100, 560],
    cam: [780, 0, FULL],
    steps: [
      { at: 0.4, cam: [1010, 200, 1.6], d: 1.0 },
      { at: 0.6, move: [1292, 137], d: 1.1 }, // Join
      { at: 2.4, cam: [780, 0, FULL], d: 0.8 },
      { at: 2.5, move: [347, 365], d: 0.9 }, // Week
      { at: 3.5, click: true },
      { at: 3.65, show: "calendar-week" },
      { at: 5.2, move: [452, 365], d: 0.8 }, // Month
      { at: 6.1, click: true },
      { at: 6.25, show: "calendar-month" },
      { at: 7.4, move: [tab.weather, tabY], d: 1.0 },
      { at: 8.5, click: true },
      { at: 8.65, show: "weather" },
      { at: 9.0, cam: [780, 150, 1.1], d: 1.0 },
      { at: 9.2, move: [1000, 340], d: 1.2 },
    ],
  },
  {
    id: "timer",
    poster: 2.0,
    duration: 8,
    frames: ["timer", "timer-live"],
    cursor: [1100, 560],
    cam: [780, 0, FULL],
    steps: [
      { at: 0.4, cam: [420, 200, 1.7], d: 1.0 },
      { at: 0.7, move: [551, 271], d: 1.1 }, // Pause
      { at: 2.6, move: [697, 271], d: 0.6 }, // Skip
      { at: 3.6, move: away, d: 0.8 },
      { at: 3.9, show: "timer-live" },
      { at: 4.0, cam: [780, 0, TOP], d: 0.9 },
    ],
  },
  {
    id: "sports",
    poster: 4.4,
    duration: 9,
    frames: ["sports-live", "sports"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(1.8, "sports"),
      { at: 2.7, cam: [780, 190, 1.12], d: 1.0 },
      { at: 3.5, move: [420, 210], d: 1.0 },
      { at: 5.2, move: [1130, 210], d: 1.1 },
      { at: 6.6, cam: [780, 0, FULL], d: 0.8 },
      { at: 6.8, move: away, d: 0.9 },
      { at: 7.6, show: "sports-live" },
      { at: 7.7, cam: [780, 0, TOP], d: 0.9 },
    ],
  },
  {
    id: "todo",
    poster: 2.0,
    duration: 8,
    frames: ["todo"],
    cursor: [1100, 560],
    cam: [780, 0, FULL],
    steps: [
      { at: 0.4, cam: [390, 175, 2.05], d: 1.0 },
      { at: 0.6, move: [420, 132], d: 1.1 }, // Add a to-do
      { at: 2.0, click: true },
      { at: 2.7, move: [736, 206], d: 0.9 }, // flag
      { at: 3.9, cam: [1080, 175, 2.05], d: 1.1 },
      { at: 4.0, move: [1255, 132], d: 1.0 }, // Clear Done
      { at: 5.6, cam: [780, 0, FULL], d: 0.9 },
      { at: 5.8, move: [1100, 560], d: 1.0 },
    ],
  },

  // Your Mac
  {
    id: "notifications",
    poster: 4.5,
    duration: 8,
    frames: ["music-live", "notification-pop", "notifications"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      { at: 0.7, show: "notification-pop" },
      ...open(2.4, "notifications"),
      { at: 3.4, cam: [780, 180, 1.12], d: 0.9 },
      { at: 3.6, move: [420, 190], d: 1.0 },
      { at: 5.0, move: [1100, 190], d: 1.2 },
    ],
  },
  {
    id: "bluetooth",
    poster: 4.6,
    duration: 8,
    frames: ["music-live", "device-pop", "bluetooth"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      { at: 0.7, show: "device-pop" },
      ...open(2.4, "bluetooth"),
      { at: 3.4, cam: [780, 190, 1.3], d: 0.9 },
      { at: 3.6, move: [330, 220], d: 1.0 },
      { at: 5.0, move: [930, 220], d: 1.2 },
    ],
  },
  {
    id: "system",
    poster: 6.4,
    duration: 9.2,
    frames: ["music-live", "hud", "brightness", "battery-low", "system"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      { at: 0.6, show: "hud" },
      { at: 1.9, show: "brightness" },
      { at: 3.1, show: "battery-low" },
      ...open(4.4, "system"),
      { at: 5.4, cam: [780, 180, 1.1], d: 0.9 },
      { at: 5.6, move: [250, 212], d: 1.0 },
      { at: 7.0, move: [1100, 212], d: 1.4 },
    ],
  },
  {
    id: "screentime",
    poster: 4.6,
    duration: 8,
    frames: ["music-live", "home", "screentime"],
    cursor: away,
    cam: [780, 0, TOP],
    steps: [
      ...open(0.6, "home"),
      { at: 1.5, cam: [780, 0, FULL], d: 0.7 },
      { at: 2.0, move: [tab.screenTime, tabY], d: 1.0 },
      { at: 3.1, click: true },
      { at: 3.25, show: "screentime" },
      { at: 3.6, cam: [780, 170, 1.1], d: 1.0 },
      { at: 3.8, move: [250, 243], d: 1.0 },
      { at: 5.2, move: [900, 210], d: 1.2 },
    ],
  },
  {
    id: "drop",
    poster: 2.2,
    duration: 8,
    frames: ["music-live", "drop-claude", "drop"],
    cursor: [520, 640],
    cam: [780, 200, 1.1],
    steps: [
      { at: 0.2, drag: true },
      { at: 0.4, move: [470, 120], d: 1.0 },
      { at: 1.3, show: "drop-claude" },
      { at: 1.5, move: [278, 262], d: 0.8 }, // Ask AI
      { at: 2.6, move: [679, 262], d: 0.9 }, // AirDrop
      { at: 3.0, show: "drop" },
      { at: 4.3, drag: false },
      { at: 4.3, click: true },
      { at: 5.0, move: [900, 600], d: 1.0 },
      { at: 5.2, show: "music-live" },
    ],
  },
];
