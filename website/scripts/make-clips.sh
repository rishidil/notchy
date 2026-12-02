#!/bin/bash
# Renders the website's looping clips (website/clips, HyperFrames) from real Notchy frames.
#   1. builds the app and renders demo frames (sample data, nothing personal) on a transparent background
#   2. renders each composition to MP4 and a still poster into website/public/clips/
# Needs Node 22.19+ and FFmpeg. Usage: ./website/scripts/make-clips.sh [open|ai|agents ...]
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
CLIPS="$ROOT/website/clips"
OUT="$ROOT/website/public/clips"
export HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1 HYPERFRAMES_SKIP_SKILLS=1
HF="npx --yes hyperframes@0.10.10"

NAMES=("$@"); [ $# -eq 0 ] && NAMES=(open ai agents)

for tool in ffmpeg cwebp node; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done

# 1. Frames from demo mode.
swift build >/dev/null
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
.build/debug/NotchIsland --demo --snapshots "$TMP" --transparent >/dev/null 2>&1
mkdir -p "$CLIPS/frames" "$OUT"
for f in music-live home claude-live claude-done claude agents-live approval-live approval; do
  cwebp -quiet -q 92 -alpha_q 100 "$TMP/$f.png" -o "$CLIPS/frames/$f.webp"
done

# 2. Video + poster per clip. Posters are the moment the island is open (what the clip is about).
poster_at() { case "$1" in open) echo 2.6 ;; ai) echo 5.0 ;; agents) echo 3.6 ;; *) echo 2 ;; esac; }
cd "$CLIPS"
for name in "${NAMES[@]}"; do
  $HF render -c "$name.html" -q delivery -f 30 -o "$TMP/$name.mp4"
  # Small, fast-starting H.264 for the web: no audio, a keyframe every 2 s.
  ffmpeg -loglevel error -y -i "$TMP/$name.mp4" -an -c:v libx264 -preset slow -crf 26 -pix_fmt yuv420p \
    -g 60 -movflags +faststart "$OUT/$name.mp4"
  ffmpeg -loglevel error -y -ss "$(poster_at "$name")" -i "$OUT/$name.mp4" -frames:v 1 "$TMP/$name.png"
  cwebp -quiet -q 84 "$TMP/$name.png" -o "$OUT/$name.webp"
  echo "$name: $(du -h "$OUT/$name.mp4" | cut -f1) video, $(du -h "$OUT/$name.webp" | cut -f1) poster"
done
