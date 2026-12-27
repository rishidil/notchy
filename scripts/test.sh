#!/bin/bash
# Runs Notchy's test suite: ./scripts/test.sh
# Works with just the Xcode Command Line Tools (points the compiler at their bundled Swift Testing framework).
# Live tests are opt-in:
#   NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh   # real Claude API calls (costs a few cents)
#   NOTCHY_LIVE_T3=1 ./scripts/test.sh                                    # talks to the running T3 Code server
#   NOTCHY_LIVE_CLAUDE_CLI=1 ./scripts/test.sh                            # runs your real `claude` (a few tokens of your plan)
#
# A run that stops partway (the test process killed, or a crash `swift test` doesn't report) never passes: Swift Testing
# ends a complete run with "Test run with N tests in M suites passed", and that line has to be there with N at least the
# number of @Test functions in Tests/. A run with --filter or --skip only needs the line.
# CHECK_ONLY=<log> ./scripts/test.sh [--filter …] checks a saved log the same way without building or running anything
# (TestSystemTests uses it).
set -euo pipefail
cd "$(dirname "$0")/.."

expected_tests() {
  # Every `@Test` outside a // comment. A parameterized test counts once, as Swift Testing counts it.
  grep -hE '@Test\b' Tests/NotchyTests/*.swift | grep -vcE '^[[:space:]]*//' || true
}
filtered() {
  for a in "$@"; do case "$a" in --filter|--skip|--filter=*|--skip=*) return 0 ;; esac; done
  return 1
}
check_log() { # <log> <filtered: 0|1>
  local summary ran want
  summary=$(grep -E 'Test run with [0-9]+ tests? .*passed' "$1" | tail -1 || true)
  if [ -z "$summary" ] && [ "$2" = 1 ]; then
    echo "error: no tests ran. Check the --filter or --skip pattern." >&2
    return 1
  fi
  if [ -z "$summary" ]; then
    echo "error: the test run didn't finish (no \"Test run with … passed\" line). It stopped partway or failed; see above." >&2
    return 1
  fi
  ran=$(echo "$summary" | sed -E 's/.*Test run with ([0-9]+) tests?.*/\1/')
  if [ "$ran" = 0 ]; then
    echo "error: no tests ran. Check the --filter or --skip pattern." >&2
    return 1
  fi
  want=$(expected_tests)
  if [ "$2" = 0 ] && [ "$ran" -lt "$want" ]; then
    echo "error: only $ran tests ran, but Tests/ has $want. The run stopped partway, so it doesn't count as a pass." >&2
    return 1
  fi
  echo "Checked: $ran tests ran (Tests/ has $want)."
}
FILTERED=0
filtered "$@" && FILTERED=1

if [ -n "${CHECK_ONLY:-}" ]; then
  check_log "$CHECK_ONLY" "$FILTERED"
  exit $?
fi

source scripts/live-activity.sh
use_buildable_sdk
if supports_live_activities; then
  set -- -Xswiftc -DNOTCHY_ACTIVITYKIT -Xlinker -weak_framework -Xlinker ActivityKit "$@"
fi
DEV="$(xcode-select -p)"
F="$DEV/Library/Developer/Frameworks"
L="$DEV/Library/Developer/usr/lib"
CMD=(swift test)
if [ -d "$F/Testing.framework" ]; then
  CMD+=(-Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L")
fi

LOG=$(mktemp -t notchy-tests)
trap 'rm -f "$LOG"' EXIT
status=0
"${CMD[@]}" "$@" 2>&1 | tee "$LOG" || status=$?
[ "$status" = 0 ] || exit "$status"
check_log "$LOG" "$FILTERED"
