#!/bin/bash
# On-screen motion check: run it on your Mac before a release, and for any change to the island's window, motion or
# keyboard focus (CI runners have no notch). See CLAUDE.md, "Tests".
#
#   ./scripts/motion-check.sh               build, play the demo journey on screen, record it, check every frame
#   ./scripts/motion-check.sh --no-build    use the existing build/Notchy.app
#   ./scripts/motion-check.sh --step 2      seconds per demo step (default 1.6)
#   ./scripts/motion-check.sh --spaces      also switch desktops for real (Control-→ and back; needs Accessibility)
#   ./scripts/motion-check.sh --events      play what macOS and Apple's island do on their own instead of the tab journey:
#                                           the charger plugged in and out, the volume key, a notification and a desktop
#                                           switch, during live activities and with the island open (see below)
#   ./scripts/motion-check.sh --keep        keep the recording (deleted after the check otherwise)
#   ./scripts/motion-check.sh --self-test   check the detector itself on synthetic recordings (a notch-shaped island
#                                           switching tabs must pass, a one-frame 90 pt snap must fail). It still
#                                           shows a demo Notchy on screen for about a minute (to get a real motion
#                                           log), but records nothing
#
# It plays Home → AI → Home, every tab, opening and closing, the timer pill, the agents capsule, a volume-indicator
# hand-over and a desktop switch through `--demo --show` (sample data, nothing saved), with a plain gray backdrop
# behind the top of the screen. It records only that strip (840 × 560 pt around the island, `screencapture -v -R`), so
# nothing else on your screen is captured, and `scripts/motion-analyze.py` compares every frame with where Notchy says the island is (NOTCHY_MOTION_LOG): the top edge leaving the screen's top, jumps
# faster than the island's animation (its spring, or the 0.15 s ease of a tab switch), blank frames (blinks), and a settled island in the wrong place. Prints PASS or FAIL with the
# frame numbers and a contact sheet of the same strip. The recording is deleted afterwards unless you pass --keep. Exit codes: 0 pass, 1 fail, 2 couldn't record (the reason is printed).
#
# --events: the events come from demo-only hooks (`DemoData`: `power-plug`, `power-unplug`, `apple-hud-key`, …), never
# from the Mac: the battery reading goes through the same path an IOKit power notification takes, and on a Mac with
# Apple's Dynamic Island its charging pill and volume HUD are scripted (`demoScriptAppleIsland`) and logged as `apple`
# lines. Besides the frame checks, the report then flags UNDER: Notchy drawn under Apple's island for more than 0.3 s.
# Nothing here runs in CI or on its own; run it by hand on a Mac with a notch or Dynamic Island.
#
# Needs ffmpeg (brew install ffmpeg), python3, and Screen Recording permission for the app you run it from (System
# Settings → Privacy & Security → Screen & System Audio Recording). It only quits what it starts; a Notchy you have
# running keeps running (the backdrop covers it while recording).
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD=1 STEP=1.6 SPACES=0 SELFTEST=0 KEEP=0 EVENTS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) BUILD=0 ;;
    --step) STEP="${2:-}"; shift ;;
    --spaces) SPACES=1 ;;
    --keep) KEEP=1 ;;
    --events) EVENTS=1 ;;
    --self-test) SELFTEST=1 ;;
    *) echo "Unknown option: $1"; exit 2 ;;
  esac
  shift
done
# Seconds per step: a positive number (the app clamps it to 0.5–30 s).
[[ "$STEP" =~ ^[0-9]+(\.[0-9]+)?$ ]] && python3 -c "import sys; sys.exit(0 if float('$STEP') > 0 else 1)" \
  || { echo "--step needs a positive number of seconds, like 1.6"; exit 2; }

for tool in ffmpeg python3 screencapture swiftc; do
  command -v "$tool" >/dev/null || { echo "motion-check needs $tool (ffmpeg: brew install ffmpeg)"; exit 2; }
done

OUT="build/motion-check/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
APP=build/Notchy.app/Contents/MacOS/Notchy

# The demo journey (each state for $STEP seconds). Mirrors `IslandSweep.journey` in RegressionInvariantTests.
TABS="home claude calendar timer weather sports todo lyrics agents shelf bluetooth system screenTime notifications"
SEQ="idle,home,tab-claude,home,tab-claude,home"
for t in $TABS; do SEQ="$SEQ,tab-$t,home"; done
SEQ="$SEQ,idle,home,idle,timer-live,apple-hud,idle,idle,agents-compact,idle,home,space-switch,home,idle"
if [ "$EVENTS" = 1 ]; then
  # What macOS does on its own, at moments that matter: closed and idle, during a live activity, with the island open.
  # Mirrors `SystemEventsJourney.states` in Tests/NotchyTests/SystemEventsTests.swift. The charger alternates in and out.
  SEQ="idle,timer-live,power-plug,idle,power-unplug,home,power-plug,home,idle,music,apple-hud-key,idle,timer-live"
  SEQ="$SEQ,apple-hud-key,idle,notification,power-unplug,idle,agents-compact,power-plug,idle,tab-claude,apple-hud,home"
  SEQ="$SEQ,space-switch,idle,power-unplug,idle"
fi
STEPS=$(echo "$SEQ" | tr ',' '\n' | wc -l | tr -d ' ')

if [ "$BUILD" = 1 ]; then
  echo "Building…"
  ./build.sh >"$OUT/build.log" 2>&1 || { echo "Build failed (see $OUT/build.log)"; exit 2; }
fi
[ -x "$APP" ] || { echo "No $APP: run without --no-build"; exit 2; }

PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM

# Plays the journey with the motion log on. Without a recording it still checks the sequence runs.
run_demo() {
  NOTCHY_MOTION_LOG="$OUT/motion.log" "$APP" --demo --show "$SEQ" --show-interval "$STEP" >"$OUT/app.log" 2>&1 &
  APP_PID=$!
  PIDS+=("$APP_PID")
  for _ in $(seq 1 100); do grep -q " screen " "$OUT/motion.log" 2>/dev/null && return 0; sleep 0.1; done
  echo "Notchy didn't start (see $OUT/app.log)"; exit 2
}

# Capture region: 840 × 560 pt centered at the top of the island's screen (global points from the main screen's
# top-left), from the motion log's screen line.
region() {
  python3 -I - "$OUT/motion.log" <<'PY'
import sys
for line in open(sys.argv[1]):
    p = line.split()
    if len(p) > 1 and p[1] == "screen":
        sx, sy, sw, sh = map(float, p[2:6]); i = p.index("main"); mx, my, mw, mh = map(float, p[i+1:i+5])
        left, top = sx - mx, (my + mh) - (sy + sh)
        print("%d,%d,%d,%d" % (left + sw / 2 - 420, top, 840, 560)); break
PY
}

if [ "$SELFTEST" = 1 ]; then
  echo "Self-test: playing the journey to get a real motion log (nothing is recorded)…"
  run_demo
  sleep "$(python3 -c "print(3 + $STEPS * $STEP + 1)")"
  kill "$APP_PID" 2>/dev/null || true
  python3 -I scripts/motion-analyze.py --self-test --log "$OUT/motion.log" --region "$(region)" --out "$OUT"
  exit $?
fi

# Screen Recording permission: without it screencapture can't record anything (macOS also blanks a process's own
# windows), so stop here with what to do.
if ! screencapture -x -R 0,0,16,16 "$OUT/permission-probe.png" 2>/dev/null; then
  cat <<EOF
BLOCKED: this app can't record the screen, so the motion check can't run.
Give it Screen Recording permission: System Settings → Privacy & Security → Screen & System Audio Recording,
turn on the app you're running this from (Terminal, iTerm, T3 Code…), reopen it, and run this again.
(To check the detector itself without recording: ./scripts/motion-check.sh --self-test)
EOF
  exit 2
fi
rm -f "$OUT/permission-probe.png"

# A plain gray backdrop behind the top of the screen (above the menu bar, below the island), so the black island is
# the only black there, whatever the wallpaper, menu bar or other windows. It covers 840 × 560 pt at the top center of
# the built-in screen (where the island is), prints that region (global points from the main screen's top-left) and
# its scale, and ignores the mouse. It quits with the check.
cat >"$OUT/backdrop.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let builtIn = NSScreen.screens.first { s in
    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
} ?? NSScreen.screens[0]
let main = NSScreen.screens[0].frame, f = builtIn.frame
let rect = NSRect(x: f.midX - 420, y: f.maxY - 560, width: 840, height: 560)
print(String(format: "%.0f,%.0f,840,560 %.0f %d", rect.minX - main.minX, main.maxY - f.maxY, builtIn.backingScaleFactor,
             builtIn == NSScreen.screens[0] ? 1 : 0))
fflush(stdout)
let w = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
w.backgroundColor = NSColor(white: 0.5, alpha: 1)
w.level = .statusBar
w.ignoresMouseEvents = true
w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
w.orderFrontRegardless()
app.run()
SWIFT
swiftc -O "$OUT/backdrop.swift" -o "$OUT/backdrop" 2>"$OUT/backdrop-build.log" || { echo "Backdrop didn't build (see $OUT/backdrop-build.log)"; exit 2; }

# Launch order matters: the backdrop goes in front of any Notchy already running, and the demo in front of it.
"$OUT/backdrop" >"$OUT/backdrop.out" 2>/dev/null & PIDS+=("$!")
for _ in $(seq 1 50); do [ -s "$OUT/backdrop.out" ] && break; sleep 0.1; done
read -r REGION SCALE MAIN <"$OUT/backdrop.out"
IFS=, read -r RX RY RW RH <<<"$REGION"
[ "$MAIN" = 1 ] || echo "Note: the island's screen isn't the main display; recording the main display may miss it."
run_demo

DURATION=$(python3 -c "print(int(3 + $STEPS * $STEP + 2))")
echo "Recording ${DURATION}s of the top of the screen ($STEPS demo steps)…"
python3 -c 'import time; print("%.4f" % time.time())' >"$OUT/capture-start"
# Only the backdrop's strip (-R, in points): nothing else on the screen is recorded.
screencapture -v -V "$DURATION" -x -R "$RX,$RY,$RW,$RH" "$OUT/recording.mov" >/dev/null 2>&1 & REC_PID=$!
PIDS+=("$REC_PID")

if [ "$SPACES" = 1 ]; then
  # A real desktop switch in the middle of the journey (needs Accessibility for this app; harmless if it's missing).
  ( sleep "$(python3 -c "print($DURATION / 2)")"
    osascript -e 'tell application "System Events" to key code 124 using control down' >/dev/null 2>&1 || true
    sleep 2
    osascript -e 'tell application "System Events" to key code 123 using control down' >/dev/null 2>&1 || true ) &
  PIDS+=("$!")
fi

wait "$REC_PID" || true
kill "$APP_PID" 2>/dev/null || true
[ -s "$OUT/recording.mov" ] || { echo "BLOCKED: screencapture didn't produce a recording"; exit 2; }

echo "Checking frames…"
set +e
python3 -I scripts/motion-analyze.py --video "$OUT/recording.mov" --log "$OUT/motion.log" --region "$REGION" --out "$OUT"
STATUS=$?
set -e
if [ "$KEEP" = 1 ]; then
  echo "Report: $OUT/report.txt (recording kept: $OUT/recording.mov)"
else
  rm -f "$OUT/recording.mov"
  echo "Report: $OUT/report.txt (recording deleted; pass --keep to keep it)"
fi
exit $STATUS
