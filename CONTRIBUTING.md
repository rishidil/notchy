# Contributing to Notchy

Thanks for helping! Notchy is a native macOS app (Swift, SwiftUI + AppKit, no dependencies) plus a Next.js website.
Read **[CLAUDE.md](CLAUDE.md)** first: who Notchy is for, the design rules for the notch and the website, copy
style, and the performance and security rules every change must follow. The
**[developer docs](https://rishidil.github.io/notchy/docs/)** explain how it's put together.

## Setup

- Apple silicon Mac with macOS 26 and **Xcode 26** (the on-device AI engine needs the macOS 26 SDK). The app itself
  runs on macOS 14+. With only the Command Line Tools, the scripts fall back to the newest installed SDK whose
  SwiftUI compiles without Xcode's macro plugins (the 27.3 SDK needs them) and print which one they used.
- Node 22 for the website.

```bash
git clone https://github.com/rishidil/notchy.git && cd notchy
./build.sh run            # build and launch from build/
./scripts/test.sh         # unit tests (offline, about 20–30 s)
cd website && npm ci && npm run dev   # website at http://localhost:3000/notchy/
```

Tip: create the self-signed `Notch Island Dev` certificate (see README → *Keep permissions across rebuilds*) so macOS
keeps permissions between builds. `--demo` launches with sample data and never saves anything.

## How changes get merged

1. **Branch** from `main` (`feature/…`, `fix/…`) and open a pull request. Fill in the template. Keep it to **one
   change**: each fix or feature gets its own PR, so CI and review look at one thing at a time. App changes bump the
   version in `Resources/Info.plist` and add a `## X.Y.Z: Title` section to `CHANGELOG.md`.
2. **CI** runs automatically ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)):
   - **App:** debug build, unit tests, release build.
   - **Website:** lint, type check, production build, size budgets and Lighthouse (desktop and mobile).
3. **CodeRabbit** reviews the PR ([`.coderabbit.yaml`](.coderabbit.yaml)). Push fixes, or reply in the thread
   explaining why a comment doesn't apply (it learns from that); you can talk to it in the PR (`@coderabbitai`
   followed by your question). See CLAUDE.md → *Code review*.
4. Once CI is green and review threads are resolved, CodeRabbit approves low- and moderate-risk PRs; the
   maintainer approves security-sensitive ones. A maintainer merges.
5. **Deploys happen on merge:** website changes publish to GitHub Pages
   ([`pages.yml`](.github/workflows/pages.yml)), and a new app version is tested, built, signed and published as a
   GitHub release ([`release.yml`](.github/workflows/release.yml)). The in-app updater picks it up.

## What reviewers look for

- **Performance:** Notchy must stay near 0% CPU when idle. No new timers or polling while nothing's happening;
  heavy work off the main thread; publish UI state only when it changes.
- **Security:** treat model output, file contents, web results, `notchy://` links, notifications and T3 Code data as
  untrusted. They must never trigger actions without the user's confirmation or reach a shell. Commands use argument
  arrays, SQLite binds parameters, secrets live in the Keychain and are never logged. See the
  [security model](https://rishidil.github.io/notchy/docs/#security).
- **Design:** keep the existing look and copy style (short, plain, friendly). The website's dark theme and colors
  stay as they are.
- **Tests:** add or update tests in `Tests/NotchyTests` (Swift Testing). Live tests against real services must be
  opt-in via environment variables and clean up after themselves. Every bug fix comes with a regression test named
  for the symptom that fails before the fix (often a new case in `RegressionInvariantTests`).
- **Motion check:** changes to the island's window, animation or keyboard focus also run `./scripts/motion-check.sh`
  on a Mac with a notch or Dynamic Island (needs ffmpeg and Screen Recording permission) and attach its result to
  the PR.
- **Docs:** update the README, CHANGELOG and website docs when behavior changes.

## Live tests (optional)

```bash
NOTCHY_LIVE_ONDEVICE=1 ./scripts/test.sh --filter Live   # Apple's on-device model
NOTCHY_LIVE_T3_CHAT=1 ./scripts/test.sh --filter Live    # a real chat through T3 Code (your Claude plan)
NOTCHY_LIVE_T3=1 ./scripts/test.sh --filter Live         # T3 Code's local API
NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh --filter Live   # Claude API (a few cents)
```

## Website performance

```bash
cd website
npm run test:perf     # build, size budgets, Lighthouse desktop + mobile (needs Chrome)
```

Budgets live in `website/scripts/check-budgets.mjs` and `website/lighthouserc*.json`.
