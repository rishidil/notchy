#!/bin/bash
# Renders the website's looping clips (website/clips, HyperFrames) from real Notchy frames.
#   1. builds the app and renders demo frames (sample data, nothing personal) at 7x on a transparent background
#   2. writes one composition per story (clips/stories.mjs → clips/<id>.html)
#   3. renders each to a near-lossless master (2560 × 1152), then into website/public/clips/:
#        <id>-hd.av1.mp4   2560 px AV1     (Retina screens, browsers that play AV1)
#        <id>-hd.mp4       2560 px H.264   (Retina screens, everything else)
#        <id>.mp4          1280 px H.264   (phones and small windows)
#        <id>-hd.webp, <id>.webp           posters at both sizes
# Needs Node 22.19+, FFmpeg (with libsvtav1 and libx264) and cwebp.
# Usage: ./website/scripts/make-clips.sh [id ...]   (default: every story). About 2 minutes per clip.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
CLIPS="$ROOT/website/clips"
OUT="$ROOT/website/public/clips"
export HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1 HYPERFRAMES_SKIP_SKILLS=1
HF="npx --yes hyperframes@0.10.10"

for tool in ffmpeg cwebp node swift; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done
ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libsvtav1 || { echo "FFmpeg needs libsvtav1 (brew install ffmpeg)" >&2; exit 1; }

# 1. Frames from demo mode, kept lossless (PNG).
source scripts/live-activity.sh
use_buildable_sdk # Command Line Tools only: pick an SDK whose SwiftUI compiles without Xcode's macros
swift build >/dev/null
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# The website shows the notch layout, so frames are always rendered as on a Mac without a Dynamic Island
# (on one, the open panel is taller and wouldn't fit the clips' frame).
.build/debug/NotchIsland --demo --snapshots "$TMP" --transparent -dynamicIsland off -simulateDynamicIsland NO >/dev/null 2>&1
rm -rf "$CLIPS/frames" && mkdir -p "$CLIPS/frames" "$OUT"
cp "$TMP"/*.png "$CLIPS/frames/"

# 2. Compositions.
cd "$CLIPS"
node build.mjs "$@" >/dev/null
IDS=("$@")
[ $# -eq 0 ] && IDS=($(node -e 'import("./stories.mjs").then(m => console.log(m.STORIES.map(s => s.id).join(" ")))'))

# 3. Master, web videos and posters. All web videos: no audio, a keyframe every 2 s, fast start.
for id in "${IDS[@]}"; do
  M="$TMP/$id.mov"
  $HF render -c "$id.html" --format mov --prores-profile hq -f 30 -o "$M" >/dev/null 2>&1
  ffmpeg -loglevel error -y -i "$M" -an -c:v libsvtav1 -preset 4 -crf 26 -pix_fmt yuv420p -g 60 \
    -svtav1-params tune=0 -movflags +faststart "$OUT/$id-hd.av1.mp4" 2>/dev/null
  ffmpeg -loglevel error -y -i "$M" -an -c:v libx264 -preset slow -crf 18 -tune animation -pix_fmt yuv420p -g 60 \
    -movflags +faststart "$OUT/$id-hd.mp4"
  ffmpeg -loglevel error -y -i "$M" -an -vf "scale=1280:-2:flags=lanczos" -c:v libx264 -preset slow -crf 19 \
    -tune animation -pix_fmt yuv420p -g 60 -movflags +faststart "$OUT/$id.mp4"
  # The poster is the story's `poster` moment (default: halfway), when the feature is on screen.
  at=$(node -e 'import("./stories.mjs").then(m => { const s = m.STORIES.find(s => s.id === process.argv[1]); console.log(s.poster ?? s.duration / 2) })' "$id")
  ffmpeg -loglevel error -y -ss "$at" -i "$M" -frames:v 1 "$TMP/$id.png"
  cwebp -quiet -q 86 "$TMP/$id.png" -o "$OUT/$id-hd.webp"
  cwebp -quiet -q 86 -resize 1280 0 "$TMP/$id.png" -o "$OUT/$id.webp"
  echo "$id: $(du -h "$OUT/$id-hd.av1.mp4" | cut -f1) AV1, $(du -h "$OUT/$id-hd.mp4" | cut -f1) H.264 HD, $(du -h "$OUT/$id.mp4" | cut -f1) H.264 small"
done
