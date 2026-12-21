#!/bin/bash
# Builds and opens the touch probe: ./scripts/touch-probe/run.sh
# Tap and swipe in its window with a finger, click with the trackpad, then with a mouse, and close the window.
# The log is saved to ~/Desktop/notchy-touch-probe.txt (event types and positions only).
set -euo pipefail
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/notchy-touch-probe"
swiftc -O main.swift -o "$OUT"
"$OUT"
