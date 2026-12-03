#!/bin/bash
# Renders the website's looping clips (website/clips, HyperFrames) from real Notchy frames.
#   1. builds the app and renders demo frames (sample data, nothing personal) at 3x on a transparent background
#   2. writes one composition per story (clips/stories.mjs → clips/<id>.html)
#   3. renders each to MP4 plus a still poster into website/public/clips/
# Needs Node 22.19+, FFmpeg and cwebp. Usage: ./website/scripts/make-clips.sh [id ...]   (default: every story)
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
CLIPS="$ROOT/website/clips"
OUT="$ROOT/website/public/clips"
export HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1 HYPERFRAMES_SKIP_SKILLS=1
HF="npx --yes hyperframes@0.10.10"

for tool in ffmpeg cwebp node swift; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done

# 1. Frames from demo mode.
swift build >/dev/null
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
.build/debug/NotchIsland --demo --snapshots "$TMP" --transparent >/dev/null 2>&1
mkdir -p "$CLIPS/frames" "$OUT"
for png in "$TMP"/*.png; do
  cwebp -quiet -q 92 -alpha_q 100 "$png" -o "$CLIPS/frames/$(basename "$png" .png).webp"
done

# 2. Compositions.
cd "$CLIPS"
node build.mjs "$@" >/dev/null
IDS=("$@")
[ $# -eq 0 ] && IDS=($(node -e 'import("./stories.mjs").then(m => console.log(m.STORIES.map(s => s.id).join(" ")))'))

# 3. Video + poster. The poster is the frame halfway through, when the feature is on screen.
for id in "${IDS[@]}"; do
  $HF render -c "$id.html" -q delivery -f 30 -o "$TMP/$id.mp4" >/dev/null 2>&1
  # Small, fast-starting H.264 for the web: no audio, a keyframe every 2 s, 1280 px wide.
  ffmpeg -loglevel error -y -i "$TMP/$id.mp4" -an -vf "scale=1280:-2:flags=lanczos" -c:v libx264 -preset slow -crf 25 \
    -pix_fmt yuv420p -g 60 -movflags +faststart "$OUT/$id.mp4"
  half=$(node -e 'import("./stories.mjs").then(m => console.log(m.STORIES.find(s => s.id === process.argv[1]).poster ?? m.STORIES.find(s => s.id === process.argv[1]).duration / 2))' "$id")
  ffmpeg -loglevel error -y -ss "$half" -i "$OUT/$id.mp4" -frames:v 1 "$TMP/$id.png"
  cwebp -quiet -q 82 "$TMP/$id.png" -o "$OUT/$id.webp"
  echo "$id: $(du -h "$OUT/$id.mp4" | cut -f1) video, $(du -h "$OUT/$id.webp" | cut -f1) poster"
done
