# Test coverage map

Each feature Notchy promises (the README feature table, `website/lib/features.ts` and the Settings window), with the
tests that check it. Suites are in `Tests/NotchyTests/` and run with `./scripts/test.sh`. Update this file when you add
a feature or a suite.

**How to read it.** *Covered* means a test fails if the behavior breaks. *Partly* means the logic is tested but not every
path (usually the SwiftUI binding, or the call into macOS). *On screen* means only a real Mac can show it: see the
checklist at the end. Property and sweep suites are marked ⟳. They check every state, size, look, screen or Mac, not
just one example.

## Shared fixtures

| Fixture | What it sweeps | Used by |
| --- | --- | --- |
| `MacProfile` (`MacProfiles.swift`) ⟳ | Every kind of Mac: MacBook Air/Pro with a notch at each size, M5 Pro/Max with Apple's Dynamic Island (pill or lens only), notch-less MacBooks, iMac, Mac mini, Mac Studio (two displays), Mac Pro; docked with an external main display, lid closed, auto-hidden menu bar; every Displays setting from Larger Text to More Space; macOS 14, 15, 26 and 27; battery or not; Apple Intelligence on or off | `MacProfileSweepTests`. Other suites can loop over `MacProfile.all` |
| `IslandConfig` / `IslandSweep` (`RegressionInvariantTests.swift`) ⟳ | Every notch size × look × screen (off screen, Dynamic Island, Dynamic Island with Now Playing, notch), and the demo journey through every state and tab | The regression net, `SystemEventsTests` |
| `Waiting.swift` | The only waits tests may use: patience counted in checks, not seconds (`TestSystemTests` enforces it) | Everything async |

## Features

| Feature | Tests | Status |
| --- | --- | --- |
| **AI: ask anything** (on-device, Claude Code, Claude via T3 Code, Claude API, routing, files) | `EngineTests`, `ClaudeCodeTests`, `ClaudeAPITests`, `AssistantServiceTests`, `StreamTests`, `AttachmentTests`, `AvailabilityOrderTests`, `KeychainOffMainTests`; live: `LiveTests` (opt-in) | Covered |
| **AI actions** (timers, to-dos, calendar events, Dark Mode, Keep Awake, Undo, Confirm for untrusted input) | `FeatureTests` (AI action tools, action center, tool gating, security hardening), `TodoPriorityTests`, `GoogleTasksTests` (Google to-dos and the AI), `SecurityReviewTests` | Covered |
| **Voice** (hold Right ⌘) | `FeatureTests` (Voice), `HomeShortcutTests` (voice finishing), `MinimalNotchTests` | Partly: microphone and speech recognition are on screen |
| **Daily brief** | `FeatureTests` (Daily brief), `MailDigestTests`, `SubagentTests` | Covered |
| **Agents (T3 Code)**: see, prompt, approve, answer | `T3Tests`, `ApprovalGuardTests`, `PanelLinkAndApprovalFixTests`, `SubagentTests`, `AgentsCompactTests`, `ReviewRoundSixTests` (command runner); live: `LiveTests` | Covered |
| **Now Playing** | `IslandOwnershipTests` (who shows music), `RegressionInvariantTests` (no redraw when nothing changed) | Partly: Spotify/Music scripting is on screen |
| **Volume & brightness HUD**, hand-over to Apple's island | `AppleHUDHandoverTests`, `RegressionInvariantTests` (HUD hand-over ⟳), `IslandMotionTests`, `HomeControlsTests` | Covered; the system HUD replacement (event tap) is on screen |
| **Notification previews** (once each, mute an app, move into the notch to open) | `NotificationTests`, `NotificationHoverTests`, `PopupGateTests`, `NotificationMuteTests` (mute from the pop-up, Unmute) | Partly: reading Notification Center's database needs Full Disk Access (on screen) |
| **Calendar** (Day/Week/Month, Today, Join, Google and Outlook accounts) | `CalendarViewTests`, `CalendarAccountsTests`, `RegressionInvariantTests` (week list opens on today ⟳) | Covered |
| **Timer & Pomodoro** | `CoverageGapTests` (Pomodoro cycle over three rounds, pause/resume/+1 min, countdown text for every second ⟳), `HomeTilesTests` | Covered |
| **Sports** | `SportsTests` (parsing, ESPN text only displayed, polling only when it matters, pop-ups, priority); live: opt-in | Covered |
| **Weather** | `WeatherReplyTests` (missing and null values), `WeatherUnitsTests` (°C/km/h and °F/mph requests, the picked unit kept over the region, rounding every tenth of a degree ⟳, the next eight hours, every sky code ⟳), `HomeTileServiceTests`, `HomeTileSizesTests`, `FeatureTests` | Covered; the city search request isn't |
| **To-Do** (priorities, Google Tasks) | `TodoPriorityTests`, `GoogleTasksTests` | Covered |
| **Live lyrics** | `CoverageGapTests` (every LRC timestamp form, odd text, the line shown at every 50 ms of a song ⟳), `IslandOwnershipTests` (lyric line beside Apple's island) | Covered; the LRCLIB request itself isn't |
| **Bluetooth** (battery, connect pop-up once per 10 min) | `PopupGateTests` (Bluetooth devices), `TrackpadGestureTests` (row scrolling), `NewMacTests` | Partly: IOBluetooth is on screen |
| **System monitor** | `RegressionInvariantTests` (redraws at most once per sample), `SystemMonitorTests` (speed units, 40-sample graphs, demo readings) | Partly: the readings themselves come from macOS (on screen) |
| **Screen Time** | `RegressionInvariantTests` (demo shows sample apps), `ScreenTimeTests` (redraws only when the minutes shown change), `ScreenTimeResetTests` | Partly: which app is in front comes from macOS (on screen) |
| **Notification history** | `NotificationTests` (each notification listed once at launch) | Partly: reading Notification Center's database needs Full Disk Access (on screen) |
| **Automatic updates** (only a build signed like this one installs) | `DeveloperModeTests` (versions, rollback, betas), `OldCopiesTests`, `CoverageGapTests` (unsigned folders, plain files, missing paths and Apple-signed apps are refused) | Covered; installing a real signed update is on screen |
| **Swipe between tabs**, touchscreen taps and swipe-up | `TrackpadGestureTests`, `TouchCloseTests`, `TabSwitchTests`, `IslandTapTests` | Covered |
| **Drop actions / file shelf** | `ReviewRoundSevenTests`, `MinimalNotchTests`, `TabStyleTests` (drag classification), `HomeShelfTests` | Partly: AirDrop, compress and email hand off to macOS |
| **Quick toggles** (Dark Mode, Keep Awake, Mute, Screenshot, Sleep Display) | `KeepAwakeTests`, `HomeControlsTests`, `HomeShelfTests`, `RegressionInvariantTests` (demo switches never change the Mac ⟳) | Covered |
| **Home builder** (tiles, sizes, layouts, Focus filter, Shortcuts action) | `HomeBuilderTests`, `HomeTilesTests`, `HomeTileSizesTests`, `HomeTileServiceTests`, `HomeLayoutsTests`, `HomeShelfTests`, `HomeControlsTests`, `RegressionInvariantTests` (preview matches the island ⟳) | Covered; Focus and Shortcuts registration is on screen |
| **Shortcut button** | `HomeShortcutTests` | Covered |
| **App shelf** | `HomeShelfTests`, `HomeTilesTests` | Covered |
| **Notch size** (Large, Medium, Small) | `MinimalNotchTests`, `IslandCompactTests`, `RegressionInvariantTests` ⟳ | Covered |
| **Look** (Black, Liquid Glass) | `IslandLookTests`, `RegressionInvariantTests` (glass ⟳) | Covered; glass itself is drawn by the window server (on screen) |
| **Battery** (charging pop-up, 20% and 10% reminders, Low Power Mode) | `BatteryTests`, `PopupGateTests` (charger, reminders), `IslandOwnershipTests`, `SystemEventsTests` (charger through the real power path; Apple's island owns the pop-up; Notchy steps aside for Apple's charging pill within one 33 ms step ⟳), `AppleHUDHandoverTests` (charger and AirPods follow Apple's island) | Covered |
| **Dynamic Island Macs** (layout beside Apple's island, Live Activities, ownership) | `DynamicIslandTests`, `IslandWindowTests`, `IslandActivityTests`, `IslandOwnershipTests`, `IslandCompactTests`, `IslandGlitchTests`, `MacProfileSweepTests` ⟳ | Covered; Apple's own animations are on screen (`motion-check.sh --events`) |
| **Every kind of Mac** (notch sizes, scalings, no notch, clamshell, several displays) | `MacProfileSweepTests` ⟳, `NewMacTests`, `DynamicIslandTests` | Covered for placement; drawing is on screen |
| **Keyboard focus and menu bar** | `AppFocusTests`, `RegressionInvariantTests` (focus across every tab ⟳) | Covered |
| **`notchy://` links** (only pre-fill, never act) | `FeatureTests`, `PanelLinkAndApprovalFixTests`, `ClaudeCodeTests` (security hardening), `IslandActivityTests` | Covered |
| **Developer mode feedback** | `DeveloperModeTests`; the server: `server/feedback-worker` tests | Covered |
| **Idle means idle** | `RegressionInvariantTests` (no repeating timer outlives the demo, nothing repeats once idle ⟳) | Covered |
| **The test system** (no early give-up, a partial run never passes) | `TestSystemTests` | Covered |

## Settings controls

| Control (Settings → …) | Tests | Status |
| --- | --- | --- |
| Features → tabs on/off, Notch size checklists | `MinimalNotchTests`, `TabStyleTests` | Covered |
| Features → Notch → Look | `IslandLookTests` | Covered |
| Features → Notch → Dynamic Island (Auto/On/Off) | `MacProfileSweepTests`, `DynamicIslandTests` | Covered |
| Features → Notch → idle logo, small logo, music & timer in the menu bar | `NotchSwitchTests` (each switch on and off, on a notch, no-notch and Dynamic Island Mac ⟳; kept after a restart) | Covered |
| Features → lyric under the notch | `DynamicIslandTests`, `IslandOwnershipTests`, `MinimalNotchTests` | Covered |
| Features → Keep agents small | `AgentsCompactTests` | Covered |
| Features → Drop actions | `MinimalNotchTests`, `ReviewRoundSevenTests` | Covered |
| Features → Launch at login | none | On screen (SMAppService) |
| Features → Replace Apple's volume & brightness pop-up | `AppleHUDHandoverTests` (Dynamic Island side) | Partly: the event tap is on screen |
| Features → Battery reminders | `BatteryTests` | Covered |
| Features → Notifications pop-ups, Full Disk Access, Unmute | `NotificationTests`, `NotificationMuteTests` | Covered; Full Disk Access is on screen |
| Features → Home → Shortcut button | `HomeShortcutTests` | Covered |
| Features → Weather → Units, Location | `WeatherUnitsTests`, `WeatherReplyTests` | Covered; asking macOS for Location is on screen |
| Features → Sports teams | `SportsTests` | Covered |
| Features → Pomodoro steppers | `CoverageGapTests` (the cycle uses whatever the steppers hold), `PomodoroSettingsTests` (same ranges as the Timer tab, every step, saved values out of range) | Covered |
| Features → Reset Screen Time History | `ScreenTimeResetTests` (every day forgotten, kept after a restart, on or off, the tab redraws) | Covered |
| Home (builder, layouts, Switch to Large) | `HomeBuilderTests`, `HomeLayoutsTests` | Covered |
| Connections → AI (engine, Claude Code, API key, model, web search) | `EngineTests`, `ClaudeCodeTests`, `ClaudeAPITests`, `AvailabilityOrderTests` | Covered |
| Connections → T3 Code, folders | `T3Tests`, `EngineTests` | Covered |
| Connections → calendars, Google Tasks | `CalendarAccountsTests`, `GoogleTasksTests` | Covered |
| AI → Let the AI act / Ask before acting / Talk to the notch / Daily brief | `FeatureTests` | Covered |
| Permissions → Allow All | none | On screen (each macOS prompt) |
| General → Updates, Efficiency mode, Show Welcome Again, Quit | `DeveloperModeTests`, `OldCopiesTests`, `EfficiencyTests` (on above 10% for a minute, off after two calm minutes, a sleep breaks the run ⟳, timers skip work asleep and halve in Efficiency mode), `AwakeStateTests` (a lit display on a locked Mac stays paused ⟳) | Covered; Show Welcome Again and Quit are plain buttons |

## Gaps worth a test next

None that a unit test can reach. Every row still marked "Partly" says what's missing, and each of those depends on
macOS itself (the microphone, Music and Spotify scripting, Notification Center's database, IOBluetooth, which app is in
front, the event tap, AirDrop): those are checked on screen, below.

## What only a real Mac shows

These can't be unit tested. Most of the motion can be checked without a person, though: `./scripts/motion-check.sh`
plays the demo journey on screen and checks every frame, and `./scripts/motion-check.sh --events` plays what macOS
and Apple's island do on their own (see below).

### Automated, on demand: `motion-check.sh --events`

Run it on a Mac with a notch or Apple's Dynamic Island, with the screen unlocked and Screen Recording allowed for the
app you run it from. It never runs in CI or on its own:

```bash
./scripts/motion-check.sh --events          # builds, plays the events, records only the strip around the island
./scripts/motion-check.sh --events --spaces # also switches desktops for real (needs Accessibility)
```

It plugs the charger in and out, presses the volume key, shows a notification and switches desktops: closed and idle,
during a timer and agents, and with the island open. All of it comes from demo-only hooks (`--demo`, sample data,
nothing saved), never from the Mac's real battery or keys. On a Mac with Apple's island, its charging pill and volume HUD
are scripted and logged, and the report adds **UNDER**: Notchy drawn under Apple's island for longer than 0.3 s.
It ends with PASS or FAIL and a contact sheet.

### By hand (the maintainer's checklist)

| Check | Mac needed |
| --- | --- |
| Plug and unplug the real charger, with the island closed, during a timer and open: Notchy never draws under Apple's charging pill | Dynamic Island (M5 Pro/Max) |
| Press volume and brightness keys with and without Accessibility allowed: Notchy steps aside before Apple's HUD reaches it | Dynamic Island |
| Play music in Spotify and Music: Apple's island shows Now Playing; Notchy's lyric line sits under it | Dynamic Island |
| An incoming FaceTime call and an AirDrop: Apple's island takes over, Notchy's pop-ups wait | Dynamic Island |
| Tap a tab, swipe up to close | Touchscreen Mac |
| Liquid Glass over a light and a dark wallpaper; Reduce transparency turns it black | macOS 26+ |
| Launch on macOS 14 or 15: no crash, glass falls back to black, the AI explains that on-device answers need macOS 26 | Any Mac on Sonoma/Sequoia (CI's macOS 15 job covers the tests after each merge) |
| Close the lid with an external display, add and remove a display while Notchy runs | Notch MacBook + external display |
| Every Displays setting (Larger Text to More Space): the island hugs the notch | Notch MacBook |
| Allow All grants each permission; Launch at login survives a restart | Any |
| An update installs and relaunches | Any, with an older release installed |
