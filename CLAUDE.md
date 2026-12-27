# Notchy: guide for developers and AI agents

Read this before changing anything. It's the source of truth for what Notchy is, who it's for, how it should look
and feel, and how we keep it fast and safe. `AGENTS.md` points here too.

## What Notchy is

Notchy turns the MacBook notch into an **AI notch**: a Dynamic Island that shows live activities (music, timers,
calendar, agents at work) and expands into tabs, with AI built in. You can ask anything (free on-device answers, or
Claude), let the AI do things (timers, to-dos, calendar events), talk to it by holding a key, get a morning brief,
and answer your T3 Code coding agents without switching apps.

**Who it's for: everyday Mac users, not engineers.** Every screen, setting, error message and web page must make sense
to someone who has never used a terminal. If a feature needs explaining, simplify the feature first, then the words.

It's free and open source (MIT), native Swift (SwiftUI + AppKit) with **no third-party dependencies**, and ships with
a Next.js website on GitHub Pages.

## Priorities (in this order)

1. **Security & privacy.** Nothing the user didn't ask for leaves the Mac, and nothing untrusted can make Notchy act.
2. **Performance.** Near 0% CPU at idle. The notch is always on screen; it must never be the reason a fan spins.
3. **Simplicity for non-technical users.** Fewer choices, clear defaults, plain words, one-step setup.
4. **Consistency.** Same look, motion and voice across the notch, Settings and the website.

## Repository map

| Path | What |
| --- | --- |
| `Sources/NotchIsland/` | The app. Start with `NotchViewModel.swift` (state, live-activity priority) and `NotchWindowController.swift` (panel, pointer sampling) |
| `Sources/NotchIsland/AssistantService.swift`, `ChatEngines.swift`, `ClaudeCodeEngine.swift`, `AssistantActions.swift` | The AI tab: four engines (on-device, Claude Code, Claude via T3 Code, Claude API), routing, AI actions |
| `Sources/NotchIsland/SportsModels.swift`, `SportsService.swift`, `SportsTab.swift` | Live scores from ESPN: pure parsing + poll planning, the service (idle unless a followed game matters), tab and team picker |
| `Sources/NotchIsland/VoiceService.swift`, `BriefService.swift`, `Permissions.swift` | Hold-to-talk, daily brief, one-step permissions |
| `Sources/NotchIsland/AgentsService.swift`, `T3Remote.swift` | T3 Code agents and answering their approvals |
| `Tests/NotchyTests/` | Swift Testing suites (`./scripts/test.sh`) |
| `scripts/motion-check.sh`, `scripts/motion-analyze.py` | On-screen motion check: records the demo journey and flags drops, jumps and blinks (see "Tests") |
| `website/` | Next.js static site (landing page + `/docs` developer docs) |
| `server/feedback-worker/` | Developer mode feedback server: Cloudflare Worker + D1 (free plan), files reports in a private repo |
| `website/lib/features.ts` | Every feature on the landing page (copy + clip), shown by `components/site/showcase.tsx` |
| `website/clips/` | HyperFrames stories for the feature clips (`stories.mjs`); render with `website/scripts/make-clips.sh` |
| `website/WEBSITE.md` | How to update the website without bloating it (read before any website change) |
| `.github/workflows/` | CI (`ci.yml`), website deploy (`pages.yml`) and app release (`release.yml`) |
| `.coderabbit.yaml`, `.swiftlint.yml` | CodeRabbit review rules and the bug-only SwiftLint rules it runs (see "Code review") |

## Design: the notch

The island is the product. Keep it calm, black and glanceable.

- **Shape & surface:** pure black island; expanded panels use white fills at 4–12% opacity for cards and controls,
  continuous corner radii of 8–16 pt. No new background colors, gradients or shadows inside the island.
- **Liquid Glass (optional look):** **Settings → Features → Notch → Look** offers Black (the default) or Liquid Glass.
  Glass is Apple's own `glassEffect`, tinted dark (`IslandLook.glassTint`) so the same white text opacities and
  4–12% card fills read over light and dark wallpapers. All of it lives in `IslandSurface` (`IslandLook.swift`); views
  never draw their own glass or check the look. The strip around the camera (`cameraBandHeight`) stays black and fades
  into the glass, because the physical notch is black and a glass bar with a black hole in it looks broken. With
  Apple's Dynamic Island the strip is the whole top band (`bandHeight`), so Apple's pill and the header sit on black.
  A closed island (notch, idle logo, Dynamic Island pill) is drawn plain black with no glass layer on every Mac, so
  idle costs the same as Black (`IslandLook.drawsGlass`); glass crossfades in only while the island is open or taller
  than the strip. Only the crossfade is animated, and the Black look draws exactly the plain black fill it always did. Glass falls back to black on macOS 14/15 and when Reduce
  transparency is on. Nothing in it animates on its own. The panel is usually not key (it takes the keyboard only for
  tabs with a text field), and AppKit draws glass in a window that isn't key subdued (flat gray frost, no rim or
  lensing), so while glass is drawn `NotchPanel` reports an active appearance (`IslandLook.keepsWindowActive`). That
  changes only how it's drawn, never keyboard focus (still `allowsKey`); Black and the black fallbacks keep AppKit's
  own answer. Use `.regular` glass: `.clear` lets text behind the island show through sharply.
- **Text:** SF system font. Titles 12.5–13 pt semibold; body 11–12 pt; captions 9.5–10.5 pt. White at 0.9 (body),
  0.6 (secondary), 0.5 (captions), 0.35 (hints). Never smaller than 9.5 pt. One exception: a Small or Large Home tile
  may show one glance number (temperature, countdown, battery %, score) at 20 pt semibold with monospaced digits, the
  way iOS widgets do. One per tile, never a word or sentence.
- **Color means something:** each tab has one tint (`NotchTab.tint`); Claude is clay orange (`Color.claude`,
  #D97757); Apple's on-device model is cyan; green = running/done, orange = needs you, red = recording or error.
  Don't add decorative color.
- **Controls:** reuse `PillButton`, `PressableStyle`, `EmptyTabMessage`. Every control on a Home tile is at least
  28 × 28 pt to click (`HomeGrid.controlHeight`); switches are labelled (`HomeSwitchButton`), sliders are 28 pt fill
  sliders (`FillSlider`). One primary action per card (tinted pill);
  the rest are neutral pills.
- **Motion:** springs (`NotchViewModel.spring`, response 0.42, damping 0.8). Symbol effects only for live states
  (recording, thinking). Nothing animates forever while idle except live activities that represent real work.
- **Live activities** follow the priority in `NotchViewModel.activity` (pop-ups, voice, timer, agent needs you, AI
  working, agents running, a followed game live, music, meeting soon). A new one must justify its place and stay one line tall.
- **Pop-ups (toasts):** one short line, under ~45 characters, with a symbol and tint. Clicking does the obvious thing.
- **Keyboard focus:** the panel only takes focus for tabs with a text field; it stays open while someone is typing.
- **Screenshots and clips:** never show personal data. Use `--demo` (sample data, nothing saved);
  `--demo --snapshots <folder> --transparent` renders the frames the website clips are made from. Offscreen snapshots
  can't capture Liquid Glass (the window server draws it), so check glass on screen with
  `--demo --glass --show <state>[,<state>…]` (each demo state for five seconds, sample data, nothing saved;
  `look-black` and `look-glass` switch the look in place).

## Design: the website

Dark, product-first, led by clips of the real app, in the spirit of the best AI product sites (Anthropic, Linear, Raycast, and
galleries like Mobbin and Refero), without the generic "AI template" look.

- **Keep the theme:** background #060608, foreground white, muted gray text. `text-brand` gradient on one phrase per
  heading. Accent palette: cyan #59d9ff, indigo #5c6bff, violet #bf59ff, pink #ff619e, orange #ffa84d, Claude clay
  #d97757. Don't introduce new colors or fonts (Geist).
- **Show the real product, in motion.** The landing page is four sections: hero, features, download, FAQ
  (see `website/WEBSITE.md`). Every feature is one box in the showcase (`components/site/showcase.tsx`, data in
  `lib/features.ts`): a 20:9 clip of the real app being used, a headline and one or two sentences. Clips come from
  demo mode via HyperFrames (`website/clips/stories.mjs`, `./website/scripts/make-clips.sh`); they zoom only into
  areas that fit whole, so text is never cut off.
- **Features are shown once:** the showcase is the only per-feature presentation. Category tabs and feature tabs
  jump to a box; swiping, scrolling sideways and the arrows move between boxes. Don't add a second list, section,
  card or screenshot for a feature.
- **No decoration:** no colored icon badges, glows, checkmark lists or emoji. Partial rows sit **centered**
  (`flex flex-wrap justify-center`), never hanging to the left.
- **No redundancy:** each idea appears once on a page. If the FAQ repeats a feature box, cut one.
- **Copy:** benefit first, short sentences, no jargon ("on your Mac", not "on-device inference"). Headlines ≤ 8
  words. Every claim must be true for the shipped version.
- **Accessibility:** alt text on every meaningful image, visible focus, links underlined (not color alone), dialogs
  via native `<dialog>`, respects reduced motion.
- **Paths:** the site lives under `/notchy`; reference `public/` files with `asset("/path")`.

## Copy (app, website, docs)

- Plain, friendly, second person. Sentence case. Say what happens and how to undo it.
- Errors say what to do next ("Connect Claude in Settings → Connections → AI"), never just what failed.
- Name settings exactly as they appear in the UI, with the path: **Settings → Permissions → Allow all**.
- No "Oops", no exclamation marks in errors, no emoji in the app UI.

## Performance rules

- **Idle means idle.** No timers, polling or observers while nothing is happening. Pause work while the display
  sleeps (`Efficiency`). Prefer events over polling; if you must poll, use `Timer.every` (coalesced) and stop it.
- **Main thread** only for UI. SQLite, file I/O, `Process` and network go to background queues; hop back to publish.
- **Publish only real changes** (`if new != old`) and throttle streams (~20 updates/s).
- **Lazy heavy objects** (audio engine, model sessions) until the user needs them; release afterwards.
- Check CPU before shipping: idle the release build for a few minutes (`ps -o cputime`), sample with `sample <pid>`.
  Notchy's own code shouldn't show up when idle. Efficiency mode kicks in above 10%.
- **Website:** CI enforces size budgets (`website/scripts/check-budgets.mjs`) and Lighthouse (`lighthouserc*.json`,
  90+ everywhere, 85+ mobile performance). Images are WebP, lazy below the fold; keep client components small.

## Security rules

Threat model: anything not typed by the user is untrusted: model output, file contents, web results, notification
text, calendar text, T3 Code data, and `notchy://` URLs (any website can open them).

- **Untrusted input never acts on its own.** `notchy://ask` only pre-fills; link text is never sent to Claude via T3
  Code; AI actions become proposals (Confirm) when files, web results or T3 replies are involved.
- **Validate model output** before acting (`ActionTools.validate`): types, ranges, lengths, dates.
- **No shells.** `Process` with argument arrays; user text via stdin. SQLite binds parameters; read T3/Notification
  Center databases read-only.
- **Secrets** live in the Keychain (`Keychain.swift`), are never logged, never put in URLs or process arguments.
- **Least privilege:** T3 token scoped to orchestration read/operate, 30-day lifetime, loopback only, revocable.
  Notchy's T3 chats run in `approval-required` mode and fail closed.
- **Links in AI answers** open only http(s)/mailto. Never open `file://` or app schemes from model output.
- **Updates** install only if signed like the running app (`UpdateService.isSignedLikeMe`) and only if this Mac's
  macOS can run them (the hidden minimum-macOS line `release.yml` adds to the notes, then the app's `Info.plist`).
- **No claude.ai login.** Anthropic doesn't allow third-party apps to use Claude.ai credentials; use T3 Code, the user's own Claude Code (Notchy only runs it, with all tools off, and never touches its sign-in) or an API key.

**Reviewing for vulnerabilities:** for any change touching input handling, AI, URLs, processes, files, tokens or
network, run a security review (in Claude Code: `/security-review`), then trace each untrusted input above to every
sensitive action. Add a test for each fix (see the "Security hardening" suite).

## Tests

- `./scripts/test.sh`: all unit tests, offline, about 20–30 s. Must pass before every PR. A run that stops partway
  fails even if `swift test` exits 0: the script checks that Swift Testing's "Test run with N tests … passed" line is
  there and that N is at least the number of `@Test`s in `Tests/`.
- Add tests next to the feature (`Tests/NotchyTests/*Tests.swift`). Suites that share static state are `.serialized`.
- **Every bug fix ships with a regression test named for the symptom** (`theIslandStaysPinnedToTheScreenTop`, not
  `testFix42`) that fails before the fix and passes after it. Prefer a property-style check that sweeps every state
  over one example: `RegressionInvariantTests` sweeps every demo state, tab, size, look and screen through every
  120 Hz step of the island's spring (the window holds the island, never more than it, top edge pinned), keyboard
  focus across every tab, idle timers, one-line live activities, the volume hand-over and desktop switches.
  `IslandCombinationInvariantTests` sweeps every pop-up over every live activity (ownership by Apple's island, then the
  size, then the priority), and `MacModelInvariantTests` a table of real Macs (every notch at every scaling, Apple's
  island, no notch, clamshell, several displays, plug and unplug, macOS 14 to 27). A bug in one of those classes gets
  a case there; a new Mac or display setup gets a row in `MacTable`. An invariant that fails on `main` is a real bug: file it and mark that test
  `.disabled("tracked: <bug>")` until it's fixed.
- **Window, motion or focus changes also run `./scripts/motion-check.sh`** on a Mac with a notch or Dynamic Island
  and attach its result (the PASS/FAIL lines and the contact sheet) to the PR. It plays the demo journey on screen,
  records only an 840 × 560 pt strip around the island over a gray backdrop (deleted after the check unless
  `--keep`), and flags the island's top edge leaving the screen's top, jumps faster than its animation (the spring, or a tab switch's ease), blank frames and
  a settled island in the wrong place. It needs Screen Recording permission for the app you run it from and an
  unlocked screen. `--self-test` checks the detector itself without recording, but still shows a demo Notchy on
  screen for about a minute. CI can't run it (no notch). `--events` plays what macOS and Apple's island do on their
  own instead (the charger plugged in and out, the volume key, a notification, a desktop switch) through demo-only
  hooks, and also flags UNDER: Notchy drawn under Apple's island. Run it for anything that reacts to system events.
- Tests never sleep for a fixed time or depend on how fast the machine is: CI runners are slow and can freeze for
  seconds. Wait on the condition (`waitUntil`, `waitUntilIdle`, `drainMainQueue` in `Waiting.swift`), inject the
  clock, or make fakes hold each step until the test releases it (`FakeT3.release`), so no intermediate state can be skipped.
  Waits live only in `Waiting.swift` (`TestSystemTests` enforces it): a second helper with the same name once won
  Swift's overload choice everywhere and gave up after 8 s on the clock.
- Live tests are opt-in and must clean up (tokens, keychain items, threads):
  `NOTCHY_LIVE_ONDEVICE=1`, `NOTCHY_LIVE_T3_CHAT=1`, `NOTCHY_LIVE_T3=1`, `NOTCHY_LIVE_CLAUDE=1` (+ API key),
  `NOTCHY_LIVE_CLAUDE_CLI=1` (your real `claude`), `NOTCHY_LIVE_SPORTS=1` (reads ESPN's real scoreboards; no account).
- Website: `cd website && npm run lint && npm run test:perf`.
- Try UI changes on the website (`npm run dev`), including mobile widths. For the notch, agents check their work with
  `build/Notchy.app/Contents/MacOS/Notchy --demo --snapshots <folder>`: it renders invisibly in the background and
  ignores the mouse, so it never covers the person's real notch. Only launch the app on screen (`./build.sh run`)
  when the person asks for it.

## Docs to update with every behavior change

- **Every PR checks whether the website or docs need a change, and makes it in the same PR** (or says "No website
  or docs change needed" in the description). Follow `website/WEBSITE.md`: usually that means editing an existing
  feature in `website/lib/features.ts`, not adding a section.
- `README.md` (features, setup, permissions, security), `CHANGELOG.md` (user-facing release notes),
  `website/lib/features.ts` + FAQ, and the developer docs (`website/app/docs/page.tsx`).
- New permission? Add it to `Permissions.swift`, the Permissions page, the README table and the docs.
- Changed a screen shown in a clip? Re-render it (`./website/scripts/make-clips.sh <id>`) and check it frame by
  frame. Clips are muted, loop, load only when on screen and have a pause button. Each comes at 2560 px (AV1 + H.264,
  for Retina screens) and 1280 px (H.264, for phones); the browser downloads one.

## Pull requests & releases

- **One change per PR.** Every fix or feature gets its own branch, PR and (for app changes) its own version, so CI
  and CodeRabbit check each change on its own and a bug traces back to one PR. Don't bundle unrelated work, even
  small fixes you notice along the way: open a separate PR for them.
- **Versions:** an app change bumps `CFBundleShortVersionString` (patch for fixes, minor for features) and
  `CFBundleVersion` (+1) in `Resources/Info.plist`, and adds a `## X.Y.Z: Title` section at the top of
  `CHANGELOG.md` (user-facing notes). Website-, docs- and CI-only PRs don't bump the app version.
- Branch from `main`, open a PR using the template. CI (app build/tests, website lint/build/budgets/Lighthouse) and
  CodeRabbit must pass; resolve review threads.
- **Approving and merging is deploying.** Nobody runs releases by hand. When a PR merges to `main`:
  - website changes publish to GitHub Pages (`pages.yml`);
  - `release.yml` runs only on pushes to `main` that touch `Resources/Info.plist` or the workflow itself. If that
    version has no published GitHub release yet, it runs the tests, builds, signs with the `Notch Island Dev`
    certificate, checks the signature, and publishes `Notchy.dmg` + `Notchy.zip` with the CHANGELOG section as
    notes. The in-app updater then offers it. A leftover draft from a failed run is deleted and recreated, and an
    older version never replaces a newer one as "latest".
- **If a release run fails,** fix the cause, then run it by hand on `main` (Actions → Release app → Run workflow).
  Later merges that don't touch `Info.plist` won't retry it. Manual runs from other branches are skipped.
- Releases must be signed with the same certificate every time, or updates are refused. GitHub has it as the
  `NOTCHY_SIGNING_P12` / `NOTCHY_SIGNING_PASSWORD` secrets in the `release` environment, which only `main` can use
  (set once with `scripts/setup-release-signing.sh`). `scripts/verify-release-signature.sh` checks a build against
  the pinned certificate fingerprint.
- Manual fallback (only if Actions is unavailable): on a Mac with the original `Notch Island Dev` certificate in
  the keychain, `./build.sh dmg`, then `./scripts/verify-release-signature.sh` (must pass; never upload an ad-hoc
  or differently signed build), then `ditto -c -k --keepParent build/Notchy.app build/Notchy.zip` and upload both.

## Code review (CodeRabbit)

Notchy has one maintainer, so CodeRabbit is the second reviewer on every PR to `main`. It reads this file,
`AGENTS.md` and `CONTRIBUTING.md` as its rulebook, plus the per-folder instructions in `.coderabbit.yaml`.

- **Before opening a PR:** run the tests above and, for anything security-relevant, `/security-review`. Title: a
  plain-language summary of the user-visible change, sentence case, under 72 characters (the title check warns
  otherwise). Draft PRs and titles containing `WIP` or `[skip review]` aren't reviewed; mark the PR ready when it is.
- **Pre-merge checks:** *Untrusted input can't act* and *No new dependencies* are errors and block the merge. *Idle
  means idle*, *Docs follow behavior* and *One change, one version* are warnings: fix them, or say in the PR
  description why they don't apply.
- **Handling comments:** read every one. Each has a "Prompt for AI agents"; use it as a starting point, but check
  the claim against the code first, because CodeRabbit can be wrong. Fix valid findings in new commits (every push
  is re-reviewed). If a finding is wrong or intentional, **reply in the thread with the reason** instead of silently
  resolving it: CodeRabbit saves the reply as a learning and stops repeating it. Resolve threads once handled.
- **Approval:** CodeRabbit approves automatically when no major or critical findings are open and it rates merge
  risk moderate or lower. Security-sensitive paths (`notchy://`, AI actions, T3, Keychain, `Process`, updates,
  entitlements, release signing) rate high and need the maintainer. Merging is deploying, so never use
  `@coderabbitai approve` or similar to get around a finding.
- **Talking to it** (comment on the PR): `@coderabbitai review` (new commits only), `@coderabbitai full review`,
  `@coderabbitai resolve`, `@coderabbitai pause` / `resume`, or ask a question about the change.
- **Changing the review rules:** a rule belongs here in CLAUDE.md first. `.coderabbit.yaml` only summarizes it for
  matching paths and custom checks, so update both together. Keep the `yaml-language-server` schema line so editors
  validate the file. Style-only linters (markdownlint, yamllint, LanguageTool) stay off; SwiftLint
  (`.swiftlint.yml`) keeps only rules that catch bugs.

## Gotchas

- **Release builds can stall** in Swift's optimizer on very large `@ViewBuilder` functions (20+ minutes). Split the
  view, or mark that one function `@_optimize(none)` (see `AgentsTab.requestCard`). Avoid key-path expressions
  inside view builders. Normal release builds take 1–4 minutes.
- **Swift Testing with only Command Line Tools** needs extra framework flags; always use `./scripts/test.sh`.
- **Foundation Models macros** (`@Generable`) don't work with Command Line Tools; build tool schemas in code
  (`DynamicGenerationSchema`, see `OnDeviceActionTool`). Weak-linked, so macOS 14/15 still launch.
- `NotchViewModel` isn't `@MainActor`; classes with main-actor state use `@MainActor` on methods/lazy properties.
- T3 Code internals (CLI, database, local API) aren't a public API: fall back gracefully ("Review in T3 Code") if they change.
