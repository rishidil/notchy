# Notchy

**[Website](https://rishidil.github.io/notchy/) · [Download](https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg) · [Developer docs](https://rishidil.github.io/notchy/docs/) · [Contributing](CONTRIBUTING.md) · [Design & engineering guide](CLAUDE.md)**

[![CI](https://github.com/rishidil/notchy/actions/workflows/ci.yml/badge.svg)](https://github.com/rishidil/notchy/actions/workflows/ci.yml)

![The AI tab in the notch](website/public/screenshots/claude.webp)

The AI notch for your Mac. A Dynamic Island with **AI built in**: ask anything from the top of your screen (free
on-device answers, Claude for the hard stuff), drop files on the notch to ask about them, and answer your coding agents'
approvals and questions without switching apps.
Native SwiftUI + AppKit, no dependencies, ~0% CPU at idle.

Hover the notch to expand it. When something's happening, the notch grows a **live activity**: the AI thinking or
searching the web, agents at work, a live game of a team you follow, now playing, timers, charging,
volume/brightness, upcoming meetings and notification previews.

## Features

| | |
| --- | --- |
| ✳️ **AI** | Ask anything from the notch. Quick questions are answered free on your Mac by Apple's model; harder questions go to Claude, through the Claude Code you already have, [T3 Code](https://t3.codes) or an API key. Files go to T3 Code or an API key (Claude Code can't open them): drop them on **Ask AI** to ask about them. Live activity while it works, a pop-up when the answer's ready |
| 🪄 **AI actions** | "Start a 25-minute focus session", "add milk to my list", "put lunch with Sam on Tuesday at 12:30": the AI sets timers, manages to-dos, adds calendar events and switches Dark Mode or Keep Awake, with Undo |
| 🎙️ **Voice** | Hold **Right ⌘** anywhere, speak, let go. Speech is turned into text by Apple, on your Mac where your language supports it |
| ☀️ **Daily brief** | The first time you open the notch each morning: meetings, weather, to-dos and timers, what your agents did overnight and the notifications you missed |
| ✨ **Agents (T3 Code)** | See, prompt and start your [T3 Code](https://t3.codes) agents, and **approve actions or answer their questions right in the notch**. Live activity while they work, alerts when one finishes or needs you |
| 🎵 **Now Playing** | Spotify & Apple Music: artwork, equalizer tinted to the album art, play/pause/skip, seekable progress |
| 🔊 **Volume & brightness HUD** | Bars pop out of the notch. Optionally replaces the system HUD entirely (on Macs with a Dynamic Island, Apple's island shows these instead) |
| 🔔 **Notification previews** | New notifications appear in the notch, once each, even if an app re-sends them (right-click to mute an app). Move past one into the notch to open it right away |
| 📅 **Calendar** | Browse your **Day, Week or Month** with previous/next buttons and **Today**, tap a day to open it, one-click **Join** for Meet/Zoom/Teams links, works with **Google Calendar** and **Microsoft Outlook** |
| ⏱ **Timer & Pomodoro** | Presets, custom timers and focus/break cycles that count down in the notch |
| 🏟 **Sports** | Live scores for the teams you follow: NFL, NBA, MLB, NHL, WNBA, college football and basketball, soccer (Premier League, La Liga, Bundesliga, Serie A, Ligue 1, MLS, Champions League), Formula 1 and cricket. A one-line live activity while your team plays ("BOS 3 – 2 NYR · 2nd 12:41"), an optional pop-up when they score, and today's games in their own tab. Scores come from ESPN's public scoreboard, no account |
| 🌤 **Weather** | Current conditions, hourly and daily forecast for where you are or a city you choose ([Open-Meteo](https://open-meteo.com), no account) |
| ✅ **To-Do** | A quick task list in the notch. Tap the flag on a to-do (or in the add field, before you press Return) to mark it Low, Medium or High, and the important ones rise to the top |
| 🎤 **Live lyrics** | Synced lyrics for Spotify & Apple Music ([LRCLIB](https://lrclib.net)), optionally under the notch |
| 🎧 **Bluetooth** | Connected devices with battery levels (AirPods, Magic Keyboard/Mouse…), connect/disconnect, pop-up on connect (once per device every ten minutes, so an iPhone that drops and rejoins doesn't pop up again and again). The first time, press **Allow Bluetooth** in the tab |
| 📊 **System monitor** | CPU, memory, network and disk with live graphs |
| ⏳ **Screen Time** | Today's usage and top apps, tracked privately on your Mac |
| 🔔 **Notification history** | Recent notifications in their own tab |
| ⬆️ **Automatic updates** | Notchy checks for new versions and updates itself in a few seconds |
| 👆 **Swipe between tabs** | Swipe sideways with two fingers anywhere over the open island to switch tabs. Everything inside a tab scrolls up and down. On Bluetooth, scroll up and down to move through your devices. On a touchscreen Mac, tap a tab to switch and swipe up on the island to close it |
| 🪄 **Drop actions** | Drag one or more files toward the top center. When the choices appear, release on Keep on Shelf, AirDrop, Compress, Copy Path, Email or Ask AI. |
| 📥 **File shelf** | Hold dropped files, drag them out anywhere later, or AirDrop them |
| ⚡ **Quick toggles** | Dark Mode, Keep Awake (uses [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) if installed; right-click for durations), Mute, Screenshot, Sleep Display |
| 🧩 **Home builder** | Pick what Home shows in **Settings → Home** (or click **Edit** on Home): drag tiles like now playing, calendar, weather, timer, to-dos, agents, switches, volume, brightness, apps, Ask AI, battery and scores onto a true-size preview, choose each tile's size (Small, Medium, Large, Wide or Tall), reorder them (drag, or **Move Earlier** / **Move Later**) and click **Save**. Click the switches row or the apps tile to choose what's in it and in what order; drop a switch tile on the switches row to put that switch in the row, or drag a switch out to give it a tile of its own. **Revert** throws away unsaved changes and **Reset to Default** brings back the tiles Home came with. The preview uses sample data and is laid out the way your notch shows Home right now: tiles with nothing to show hide on their own (turn that off per tile), and the preview lists them with the reason. Each size shows more (the builder says what each one adds), Small tiles are one click (play, start your last timer, flip a switch, open the tab), and tiles never show an empty card: Calendar hides on a free day or says you're free, an idle timer offers one-click starts and To-dos says "All done". Weather, agents and scores tiles work even with their tab off. Switches are labelled and show when they're on (a Medium switches row holds 3, Keep Awake, Mute and Dark Mode unless you pick others; Wide holds all five), and volume and brightness are 28 pt fill sliders. Home tiles show at the Large notch size (Settings → Home offers **Switch to Large**). Keep up to 8 named **layouts** (pick one at the top of **Settings → Home**: add, duplicate, rename, delete, **Use on Home**), switch from the layout name next to **Edit** on Home, let a Focus switch them (**System Settings → Focus →** a Focus **→ Add Filter → Notchy**), or use the **Set Notchy Home layout** action in Shortcuts. The apps tile's apps are the same in every layout |
| 👉 **Shortcut button** | One button on Home, next to the quick toggles, that does what you choose in **Settings → Features → Home → Shortcut button**: ask AI (the default), talk to AI, start a focus timer, add a to-do or show today's brief |
| 🚀 **App shelf** | Your favorite apps one click away (`+` to add, right-click to remove) |
| 📏 **Notch size** | Choose **Large** (the notch you know), **Medium** or **Small** in **Settings → Notch size**. Medium and Small are rebuilt to show only the essentials: icons, short numbers and a smaller open panel. For each, you tick which live activities appear in the closed notch and which tabs appear in the open panel |
| 🫧 **Look** | **Black** (the default) or **Liquid Glass** in **Settings → Features → Notch → Look** (macOS 26 or later). Glass lets your wallpaper show through the open notch and pop-ups; the strip around the camera stays black |
| 🔋 **Battery** | Charging animation when you plug in, battery level in the header. When you're not plugged in, a reminder pops up at 20% and again at 10%; click it to turn on Low Power Mode (on Macs with a battery, turn the reminders off in **Settings → Features → Battery → Battery reminders**) |

**Make it yours:** a Settings window opens on first launch so you can choose which tabs your notch shows and in what
order, toggle features, and grant only the permissions you need. Reopen it from ⚙︎ → **Settings…**. While Settings is
open, Notchy shows in the Dock and the menu bar with its own menus, so copy, paste and ⌘W work as usual. Close it and
Notchy leaves the Dock and hands the menu bar and keyboard back to the app you were using.

**Liquid Glass look:** prefer glass to black? Choose **Settings → Features → Notch → Look → Liquid Glass** (macOS 26
Tahoe or later). The open notch and pop-ups (and, on Macs without Apple's Dynamic Island, the volume and
brightness display) let your wallpaper show through, while the strip around the camera stays black so the notch still
looks like one piece. The closed notch stays plain black. Black is the default. If **Reduce
transparency** is on in **System Settings → Accessibility → Display**, the notch stays black.

**Bigger tab buttons:** find the tabs hard to see or click? Choose **Settings → Features → Notch → Tab buttons → Large**.
The buttons get bigger, and you can slide across them and lift on the one you want. **Automatic** (the default) uses
Large on a Mac with a Dynamic Island and Standard on every other Mac. If many tabs are on, Large buttons that don't
all fit beside the notch get a row of their own. (The Large notch only: Medium and Small keep their own smaller buttons
unless a Dynamic Island is in use.)

#### Notch size: Large, Medium, Small

**Settings → Notch size** has three sizes. **Large** is the notch Notchy has always had and keeps using your tabs from
**Settings → Tabs**. **Medium** and **Small** are rebuilt for people who want less, and each has its own choices:

| | Closed notch | Open panel |
| --- | --- | --- |
| **Large** | Icons plus a line of text under the notch (with a Dynamic Island: an icon and a number in one slim capsule beside Apple's island; see below) | Every tab you turned on |
| **Medium** | A slim icon and a short number or word beside the notch; one slim line underneath only for notifications, pop-ups, scores and what you're saying (with a Dynamic Island, the score sits beside Apple's island instead) | Narrower and denser; the tabs you pick, plus a compact Home and Timer |
| **Small** | Barely wider than the notch: icons, dots and numbers only (a ring for the timer, a dot when an agent works or needs you). Notification previews are just their icon; a short text pop-up (like “Path copied”) or “Timer finished” gets a slim line of text under the notch | A small single column with only the tabs you pick: Home, AI, Calendar, Timer, To-Do, Agents, Notifications, Sports. On a MacBook with a Dynamic Island, Medium and Small panels apply too, below Apple's island |

Under **Show in Medium** and **Show in Small**, tick the live activities you want in the closed notch (timer, an
agent needs you, agents working or done, AI answering, a meeting about to start, music, live scores, notifications,
battery and charging, devices connecting, volume and brightness, updates and notices) and the tabs you want in the
open panel, in the order you set in **Settings → Tabs**. Small starts with the timer, agents that need you, the AI
answering, meetings, music and updates; Medium adds agents at work, notifications and battery. Medium and Small follow Large for the AI tab (on if Large has it on, off if you turned it off there) until you
change that size's own tabs; after that, the size keeps its own AI choice, so turn AI off there too. Turn it
off at a size and hold-to-talk stops there too (Settings says so next to the switch), and a link or a question that needs
the AI tells you it's off instead of doing nothing. Hold-to-talk always shows, since it's you talking to Notchy, and
short confirmations of things you just did ("Path copied", "Compressing…", "Low Power Mode is on") always show too.
Activities that need a tab (agents, scores) turn that tab on for you. While Medium or Small is on, **Settings → Tabs**
says so and points you to **Notch size**. While **Replace Apple's volume & brightness pop-up** is on, volume
and brightness always show, so you never lose that feedback. On a MacBook with Apple's Dynamic Island, the sizes follow
the same rule as Large: Apple's island keeps music, volume and brightness, and AirPods or Beats connecting, so those
have no switch (Settings says so) and never show twice. Other devices still pop up in Notchy, and **Devices connecting**
controls them. Switching size animates, and your choices are saved.

### MacBook Pro with a Dynamic Island

Notchy automatically recognizes the [14-inch and 16-inch MacBook Pro with PROLED XDR](https://support.apple.com/en-us/108052).
It stays on the built-in screen even if another monitor has focus. Close the lid and Notchy uses the regular
external display layout. The top row of the open island is as tall as the menu bar (45 points on the 14-inch MacBook Pro with
M5 Pro and macOS 27), so the tab title, battery and gear line up with it at every **Settings → Notch size** and
display scaling.

- **With a finger**, tap the laptop icon in the menu bar to open or close Notchy. To hide that button, turn off
  **Settings → Features → Notch → Show Notchy in the menu bar**.
- **With a pointer**, push to the very top center of the screen, even during a Live Activity.
  You can also use the top edge on either side of the island. Click the activity itself to use Apple’s controls.
- **To switch tabs**, tap an icon or slide across adjacent icons and lift on the one you want. Lift outside the
  row to cancel. The buttons stay in place when you switch tabs. These large buttons are the **Automatic** choice
  for **Settings → Features → Notch → Tab buttons**; you can use them on any Mac, or pick **Standard** here.
- Tabs share a rounded black panel with the compact island. If they need more room, they get their own row
  with a preview of the tab name as you slide. When Notchy detects a larger card, like Now Playing,
  the whole panel moves below it, including pop-ups, scores and their buttons.
- Live activities fit the island: agents at work, the AI answering and live scores sit right beside Apple's island
  in one black capsule exactly as tall as Apple's pill, an icon on the left and a dot, count or score (like "3–2") on
  the right, with no second line (at the Large and Medium sizes). Hover or click to see the details. Only notifications, pop-ups, "Timer finished", what you're
  saying and the lyric you asked for get a slim line of text under it.
- If you build Notchy yourself with Xcode and the macOS 27.3 SDK (the download doesn't include this yet), it can show a
  timer, AI progress or agent counts inside Apple’s island on macOS 27.3 or later. Open the activity to go to the matching tab. Only one status appears at a time, with timers
  first. No prompts, answers or thread titles appear in it. Apple decides which apps share the island. While one
  is showing there, Notchy hides its own copy; anything else that needs you (an agent, while your timer is in
  Apple’s island) still shows beside it, as do scores, your next meeting and lyrics.
- In those builds, if macOS needs Notchy in front, right-click Notchy and choose **Show in Dynamic Island**. If Live Activities
  are unavailable or dismissed, Notchy keeps its usual status beside the island. macOS doesn’t say whether an
  accepted activity is really showing. If macOS stops responding, Notchy shows the item itself, so both may
  briefly show.
- Apple handles what macOS shows itself: music, volume and brightness, and AirPods or Beats headphones connecting.
  Notchy hides its own pop-ups for those. Other devices (keyboards, mice, speakers and so on) and call banners
  still get Notchy’s pop-up. Home keeps your other controls in one column.
- When you change the volume or brightness, Notchy moves aside as Apple’s island grows to show it, and slides back
  as soon as it shrinks, even with Notchy open. It moves the moment the change happens, to the size Apple showed
  last time, so it's out of the way as the indicator appears. If you’ve already allowed Accessibility (for hold-to-talk, say), Notchy reacts to the key itself, even at
  full volume or brightness. Notchy never asks for Accessibility just for this.

If detection is wrong, choose **Settings → Features → Notch → Dynamic Island → On** or **Off** on a MacBook running
macOS 27 or later. Choose **Automatic** to reset it. Changes take effect immediately on the built-in screen.

When macOS draws the island inside the menu bar, Notchy checks where it accepts clicks without clicking
anything or recording your screen. If macOS doesn’t report the area, Notchy estimates its size.
If something overlaps, right-click Notchy and choose **Copy Diagnostics**. The Dynamic Island lines include
the detection method, display number and window sizes and positions, without window titles or contents.

## Download (no Terminal needed)

Works on any Mac with Apple silicon (M1 or newer) running macOS 14 Sonoma or later, with or without a notch.
Intel Macs aren't supported. What's different on each Mac:

- **MacBook with a notch:** Notchy grows out of the notch.
- **No notch** (an M1 MacBook Air or 13-inch MacBook Pro, an iMac, Mac mini, Mac Studio or an external display):
  Notchy appears as a slim pill at the top center of the screen when something happens, and opens when you push the
  pointer there.
- **MacBook Pro with Apple's Dynamic Island** (macOS 27): Apple's island shows music, volume, brightness and
  charging, and Notchy sits beside it (see [above](#macbook-pro-with-a-dynamic-island)).
- **macOS 14 Sonoma and 15 Sequoia:** everything works except Liquid Glass and the free answers on your Mac, which
  need macOS 26 (free answers also need Apple Intelligence). Claude works on every version.

To install:

1. **[Download Notchy.dmg](https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg)**
2. Open the downloaded file and drag **Notchy** onto the **Applications** folder
3. Open **Applications** and double-click **Notchy**. macOS will say it *"could not verify"* the app; click **Done**
   (this happens because the app isn't sold through Apple, not because anything is wrong)
4. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *"Notchy was blocked"*.
   Confirm with your password or Touch ID. You only do this once
5. In the welcome window, pick your tabs, click **Next: Permissions**, then **Allow All**. macOS asks for everything
   your tabs need in one go (calendar, microphone and speech recognition for voice, automation for music and Dark Mode,
   Accessibility for the talk key), so no feature stops to ask later. Updating from an older version? Notchy shows a
   *"finish setup"* pop-up once that opens the same page.

To store or share files, drag them toward the camera. Keep holding the mouse button until your chosen action lights up. Release on **Keep on Shelf** to hold the files in Notchy or on **AirDrop** to choose a recipient. If the choices do not appear, check **Settings → Features → Notch → Drop actions when dragging files onto the notch**. Enable the Shelf tab to use Keep on Shelf.

To open Notchy, hover over the notch. On a MacBook Pro with a Dynamic Island, or a display without a notch, push the
pointer to the very top center of the screen. It closes when the pointer moves away. On a touchscreen Mac, tap the
island to open it and swipe up on it to close it (start the swipe outside any list, since dragging a list scrolls it).
It also closes by itself a few seconds after you stop touching it, or when you tap somewhere else, but not while
you're typing in it. If you opened it with the laptop button in the menu bar, it stays open until you tap that button
again or tap somewhere else.

To quit or change settings, right-click the island or use the ⚙︎ in the expanded view. With Settings open, you can
also choose **Notchy → Quit Notchy** in the menu bar or press ⌘Q.
Right-click the island and turn on **Launch at Login** so it starts with your Mac.

## Build from source

Requires an Apple silicon Mac with macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`).
With only the Command Line Tools, the macOS 27.3 SDK can't compile SwiftUI's `@State` (its macro plugin comes with
Xcode), so `./build.sh` and `./scripts/test.sh` use the newest installed SDK that can and say so. Builds made that way
use Notchy's own island layout instead of Apple's Live Activities.

```bash
git clone https://github.com/rishidil/notchy.git
cd notchy
./build.sh install     # builds, copies to /Applications and launches
```

With the macOS 27.3 SDK or newer, `./build.sh` embeds and signs the WidgetKit extension. The app still runs on
macOS 14 and later. Earlier SDKs build the local layout only. Plain `swift build` builds the executable alone.

Other commands: `./build.sh` (just build into `build/`), `./build.sh run` (build + relaunch from `build/`) and `./build.sh dmg` (make the installer disk image).


## AI in the notch

The **✳️ AI** tab answers questions from the top of your screen with four engines. Use whichever you have; you don't
need all of them.

| Engine | Cost | Best for | Setup |
| --- | --- | --- | --- |
| **On-device** (Apple's built-in model) | Free | Quick questions, rewording, short text files. Private and works offline | macOS 26 with Apple Intelligence turned on. Nothing else |
| **Claude Code** (your own `claude` app) | Whatever you signed in to Claude Code with: usually your Claude plan, or a Console (pay-as-you-go) account | Quick questions without T3 Code. Answers questions only: no files, no web | [Claude Code](https://claude.com/product/claude-code) installed and signed in (run `claude` in Terminal once). Notchy finds it by itself |
| **Claude via T3 Code** | Your Claude plan (no API credits) | Files, harder questions, web lookups | [T3 Code](https://t3.codes) installed, with Claude signed in |
| **Claude API** | Pay per use, billed by Anthropic | The same, plus web search with sources | An API key from [platform.claude.com](https://platform.claude.com/settings/keys) (or an `ant auth login` sign-in) |

**Automatic** (the default) sends short questions to the on-device model and files or bigger questions to Claude
(Claude Code first, then T3 Code, then the API; files go to T3 Code or the API, because Claude Code can't open them). Under an on-device answer, **Ask Claude instead** re-asks it with Claude. To always use
one engine, pick it in **Settings → Connections → AI** or in the menu next to the tab title.

Using it:

- **Ask anything.** Type and press Return. Answers stream in; right-click one to copy it. **New Chat** starts over.
- **Ask about files.** Drag files onto the notch and drop them on **Ask AI**. They appear as chips above the text box;
  ask your question, or just press Return for a summary. Claude reads images, PDFs, text and code files, and folders
  (it gets a listing of what's inside). The on-device model reads short text files only.
- **Keep working.** Move away and the closed notch shows *"Claude is searching the web · …"* and then the answer as it
  streams; a pop-up tells you when it's done.
- **Models:** Claude via T3 Code and the Claude API use Claude Sonnet 5.5 by default, with Opus 5.5 and Haiku 5.5 in
  Settings. Claude Code uses the model set in Claude Code.
- **From Shortcuts or Raycast:** `notchy://ask?q=What%27s%20a%20good%20name%20for%20a%20cat` opens the AI tab with the
  question filled in. You press Return to send it (links can come from any website, so they never send by themselves).

### AI actions

Ask the AI to do things and it does them:

- **Timers & focus:** "set a timer for 12 minutes", "start a Pomodoro", "stop the timer"
- **To-dos:** "add call the bank to my list", "add pay rent, high priority", "check off the bank"
- **Calendar:** "put dentist on Friday at 3pm for an hour" (adds it to your default calendar)
- **Mac:** "turn on Dark Mode", "keep my Mac awake for 2 hours"
- **Look-ups:** "what's on my calendar tomorrow?", "what's left on my list?", "will it rain?", "brief me" (look-ups work with the on-device model and the Claude API)

Every action shows up in the chat with **Undo**. By default the AI acts right away; switch on **Ask before acting** in
**Settings → Connections → AI actions, voice & daily brief** to get a **Confirm** button instead, or turn actions off
there. Actions always ask first when the request involves content from outside (files you dropped, web pages Claude
read, a `notchy://` link, or a reply from T3 Code), so a document or web page can't make the AI act on its own.

### Voice

Hold **Right ⌘** anywhere (or Right ⌥, set in **Settings → Connections → AI actions, voice & daily brief → Talk to the notch**), say your question, and let go. The closed notch shows what you
said as you speak, and the answer arrives like any other. The AI tab also has a mic button. Speech is turned into text
by Apple's speech recognition, on your Mac for languages that support it (otherwise Apple's speech service, as with
dictation). Notchy only watches for that one key (never your typing). The microphone is on while you hold the key, or
after you click the mic or a Talk to AI Home button, until you click again or 60 seconds pass. It needs Microphone, Speech Recognition and Accessibility (for the hold-to-talk key);
**Settings → Permissions → Allow All** sets them up together with everything else.

### Daily brief

The first time you open the notch each morning (after 5am), the Home tab shows a short brief: today's meetings with a
**Join** button, the weather, open to-dos and timers, which T3 Code agents finished, failed or are waiting since last
night, and a count of the notifications you missed. Apple's on-device model writes the one-line summary, and Notchy drops it if it brings
up a meeting, agent, to-do, timer, notification, rain or snow that your brief doesn't have; then, or without Apple
Intelligence, a plain summary is used instead. Dismiss it with ✕, bring it back with **Brief me** in the AI tab, or turn
off **Show a daily brief each morning** in **Settings → Connections → AI actions, voice & daily brief**. It's put together entirely on your Mac.

### Claude Code

If the `claude` command is installed on your Mac (`~/.local/bin`, `~/.claude/local`, Homebrew or anywhere on your PATH),
**Settings → Connections → AI** shows *Claude Code: Found* with the switch **Use Claude Code for Claude questions** (on by
default). Notchy then uses it for Claude questions instead of T3 Code, on the account you already signed into it
with (usually your Claude plan). Not signed in? Open Terminal and run `claude` once. Notchy can't tell that you're signed
out until a question fails, so the first question after signing out is passed on to the next engine (T3 Code or your API
key, or Apple's model) with a note saying how to fix Claude Code, if one of them is set up. Until you sign in, Automatic
skips Claude Code, and **Refresh** in Settings tries it again. If nothing else is set up, you see the error instead.

It's built to be safe for quick questions: Notchy runs it with every tool turned off (no commands, files, web or MCP
servers), in an empty folder, with your question sent through standard input rather than the command line, and nothing
saved to Claude Code's history. Your own Claude Code settings and hooks aren't loaded for these questions (a hook your
company manages for everyone still applies, because only your IT admin can change that). Notchy also removes
`ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` and the switches for Amazon Bedrock, Google Vertex AI and Microsoft Foundry
(`CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX`, `CLAUDE_CODE_USE_FOUNDRY`) from the environment it hands to
`claude`, so an inherited key or cloud setting can't redirect a question: Claude Code uses its own sign-in. That sign-in
decides who pays: a Claude plan, or an Anthropic Console (pay-as-you-go) account. If you only ever used Claude Code
through a cloud provider, it will report that it isn't signed in. Notchy doesn't touch its sign-in and never offers a
login of its own. Actions work the
same way as with T3 Code (the reply asks Notchy to do something) and always wait for your **Confirm**. It looks for
`claude` once, again when you open Settings → Connections, and after an error, never in the background, and not at
all while the switch is off.

### Claude via T3 Code

Each chat becomes a thread in a **"Notchy"** project in T3 Code, so you can reopen or continue it there (and on your
phone with T3 Connect). It runs on the Claude plan you've signed into T3 Code with, so there are no API credits to buy.
The chats project is kept out of Notchy's Agents tab. Files you drop on **Ask AI** are copied into
`~/Library/Application Support/Notchy/Chats/files` so Claude can read them. If Claude needs an approval mid-answer, it
shows up right in the chat.

Why not just "Sign in with Claude"? Anthropic doesn't allow other apps to offer Claude.ai login or use subscription
credentials on your behalf. Running chats through the Claude Code that you signed into yourself (directly, or inside T3
Code), or using your own API key, are the supported routes.

### Claude API

Paste a key in **Settings → Connections → AI → API key and options** and click **Save**. It's checked straight away and
stored in your keychain. An `ant auth login` sign-in or `ANTHROPIC_API_KEY` is picked up automatically. Max, Ultra and
Team plans include monthly API credits you can link to your Console account
([details](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers)).

Privacy: on-device answers never leave your Mac. With Claude, what you type into the AI tab, the files you drop on
**Ask AI** and anything it looks up on your Mac to answer (like your to-dos or calendar) are sent to Anthropic.
Notification content, screen time and the shelf aren't.

For how it all works under the hood, see the **[developer docs](https://rishidil.github.io/notchy/docs/)**.

## Connect T3 Code agents

Notchy can show your [T3 Code](https://t3.codes) agents in the notch.

1. **Install T3 Code** and open it once. That installs the `t3` command Notchy uses (`~/.local/bin/t3`).
   If it's missing, open T3 Code again, or run `t3 install` from T3 Code's terminal.
2. **Add your projects in T3 Code** as usual.
3. **Turn on the tab:** Notchy ⚙︎ → **Settings → Tabs** → switch on **Agents (T3 Code)**
   (or **Settings → Connections → T3 Code agents → Turn On Agents Tab**).
4. Check **Settings → Connections → T3 Code agents**: it should say *Connected* and list your projects. If a project is missing,
   click **Add Folder…** and choose its folder.

What you get:

- **Agents tab:** every thread across your projects, sorted by *Waiting for you*, *Working*, *Done*
  (not yet reviewed), then the rest. Helpers an agent starts (sub-agents) show under the same project, marked
  *sub-agent*, and count like any other agent. They pop up only when they need you, not when they finish, and you
  approve or answer them in the notch; to tell one something else, reply to the agent that started it. Click one to see its latest replies and send a message; a busy agent gets it as its
  next turn. **+ New** starts an agent in any project. **Open in T3** jumps to the project in the desktop app.
- **Approve and answer in the notch:** when an agent asks to run a command or change files, its request appears with
  **Approve**, **Approve for Session** and **Decline**. When it asks you a question, pick an option (or type your own
  answer) and it carries on.
- **Live activity:** while agents run, a small green dot sits beside the notch (with a count if several are working),
  so the notch doesn't drop down. When an agent needs you, the notch drops down for a moment (*"T3 has a question for
  you · Migrate the users table"*), then the dot turns orange. Click it to open that thread with its request ready to
  answer. Prefer the full line under the notch (*"Fix the login bug · Working · 3m"*)? Turn off
  **Settings → Features → Notch → Keep agents small while they work**. (On a MacBook Pro with a Dynamic Island, agents always
  stay small beside Apple's island, so that setting isn't shown there.)
- **Pop-ups** when an agent finishes, needs an approval or has a question. Click one to open that thread.

Good to know:

- **How approvals work.** The first time you approve or answer from the notch, Notchy asks T3 Code for its own access
  token (`t3 auth session issue`, limited to reading and operating threads). It's kept in your keychain and sent only to
  the T3 Code server on your Mac. Revoke it any time in **Settings → Connections → T3 Code agents → Disconnect**.
  **Review in T3** is always there if you'd rather decide in the app.
- **Private and light.** Notchy calls T3 Code's own `t3 thread list/show/send/start` commands, and reads thread
  status, pending requests and project folders from T3 Code's local database (read-only) so it can react instantly
  without polling the CLI. Nothing leaves your Mac.
- If a T3 Code update changes its database, Notchy falls back to the CLI automatically.

## Security

- **Links can't make the AI do things.** `notchy://ask` only fills in the question; a person has to press Send. Text
  from a link never goes to Claude via T3 Code, and any action it leads to needs confirming.
- **Outside content can't either.** When files you dropped, web pages Claude read, or a T3 Code reply are involved,
  actions become proposals you confirm.
- **Claude Code can only talk.** Notchy starts your `claude` with all tools off, no MCP servers, nothing saved and an
  empty working folder, sends your question through standard input, and stops the run if it reports a tool that could act. It
  never reads or stores its sign-in.
- **Claude via T3 Code asks first.** Notchy's T3 Code chats run in T3 Code's *approval-required* mode, so Claude asks
  before running a command or changing a file (the request shows up right in the chat). If that mode isn't available,
  Notchy won't start the chat rather than fall back to full access.
- **Model output is checked.** Tool arguments are validated (ranges, lengths, dates) before anything runs, and links in
  answers only open web and email addresses (never `file://`, `notchy://` or other apps).
- **Secrets stay put.** The Claude API key and the T3 Code token live in the keychain. The token is limited to reading
  and operating threads, expires after 30 days, is only ever sent to T3 Code on this Mac, and can be revoked in Settings.
- **Shortcuts and Focus can only switch layouts.** The **Set Notchy Home layout** action and the Focus filter pick one
  of your own saved Home layouts by its id; anything else is refused. They can't add, change or delete a layout, and
  no link or website can switch it.
- **Updates are verified.** An update is installed only if it's signed with the same certificate as the running app.
- **It gives your keyboard back.** The island takes typing only while it's open on a tab with a text field (AI,
  To-Do, Agents), and returns it to the app you were using as soon as it closes. Notchy comes to the front only for
  something of its own: Settings, a file picker, AirDrop, or (in builds with Live Activities) briefly for **Show in Dynamic Island**. When that's done, it hands
  the menu bar and keyboard back.

Found a security problem? Please open an issue on GitHub.

## Performance

Notchy is built to stay out of the way: about 1–3% CPU with music playing on an M-series Mac.

- It checks the pointer position on a light timer instead of reacting to every mouse event (high-rate mice send up to
  1,000 a second), and pauses background work while the display is asleep or the Mac is locked.
- It measures its own CPU every 30 seconds. If it ever averages over 10%, or the Mac is in Low Power Mode, it switches to
  **efficiency mode** and halves all background work. Control it with **Settings → About → Efficiency mode**.
- Seeing high CPU? Right-click the island → **Copy Diagnostics** and paste it into an issue. The report lists your Mac model,
  displays, which features are on and the CPU history, with no names, titles or personal data.

## Updates

From version 1.3, Notchy updates itself. It checks GitHub at launch and every 12 hours (turn off **Check for updates automatically** in **Settings → About**), shows
*"Notchy 1.x is available"* in the notch, and updates in a few seconds when you click it, keeping your settings and
permissions. Before installing, it verifies the download is signed with the same certificate as the app you're running.

**What carries over:** your settings, your saved Claude API key and T3 Code sign-in (in your keychain), and the
permissions you gave (Accessibility, Calendar and so on). Every version is signed with the same certificate, which is
how macOS knows the new version is the same app. **Old copies are cleaned up:** after an update, any older Notchy left
directly in Applications (such as "Notchy 2.app") moves to the Trash, and a pop-up tells you. Drag it out of the Trash
to undo. Backups in a subfolder, and copies elsewhere, are never touched.

> Coming from 1.2.1 or earlier? Download 1.3 once from the website; after that, updates are automatic.

### Developer mode (early testers)

**Settings → Developer** is a members area for people helping us build Notchy. Ask the Notchy team for the password.
Members can:

- **Go back to any earlier version** in **Versions**. Notchy reopens on that version and pauses automatic updates so it
  stays there; press **Resume Updates** to turn them back on.
- **Get beta versions** before everyone else. Betas arrive as regular updates.

Leave any time from the same page: betas turn off and automatic updates turn back on. Every version, old or new, is
installed only if it's signed with the same certificate as the running app.

The password keeps this area out of everyday users' way; it isn't a security boundary (Notchy is open source and
nothing in Developer mode can harm your Mac). Only a salted hash of it is in the code. To change it, run
`./scripts/developer-password.sh` and paste the two lines it prints into `DeveloperMode.swift`.

## Permissions

Set them all up once in **⚙︎ → Settings → Permissions → Allow All** (the welcome window ends there). Anything you
skip is asked the first time a feature needs it.
Full Disk Access and Accessibility are switched on in System Settings: Notchy opens the right page.

| Feature | Permission | How |
| --- | --- | --- |
| AI (on-device) | Apple Intelligence turned on (macOS 26+) | System Settings → Apple Intelligence & Siri |
| AI (Claude) | Claude Code or T3 Code signed in to Claude, or an Anthropic API key | Settings → Connections → AI |
| Voice | Microphone, Speech Recognition, and Accessibility for the hold-to-talk key | Settings → Permissions → Allow All |
| Calendar tab, Home, daily brief, AI calendar events | Calendars | Asked on first launch (also in **Allow All**) |
| Weather | Location (or **Settings → Features → Weather → Location → Choose a city**) | Prompted when the Weather tab is on, or a Weather tile is on Home (also in **Settings → Permissions → Allow All**). Your approximate location goes to Open-Meteo for the forecast |
| Bluetooth tab, or Devices connecting | Bluetooth | Asked when you press **Allow Bluetooth** in the Bluetooth tab, **Settings → Permissions**, or **Allow All** (needed when the Bluetooth tab is on, or Devices connecting is on at Medium or Small) |
| Music controls, Dark Mode, Amphetamine | Automation (Spotify / Music / System Events / Amphetamine) | Asked by **Allow All** (Music, Spotify and Amphetamine only while they're open), or on first use |
| Notification previews & history | **Full Disk Access** | ⚙︎ → *Enable Notification Previews (Full Disk Access)…* or **Settings → Permissions**, then add **Notchy** with `+` |
| Replace system volume/brightness HUD | **Accessibility** | ⚙︎ → *Replace System Volume & Brightness HUD*, then allow it (not on Macs with a Dynamic Island) |
| Low Power Mode (from the battery reminder) | Your Mac password, asked each time you click the reminder to turn Low Power Mode on (not when it's already on). Not a permission, so it isn't in Allow All | Click the reminder; if you cancel, Notchy opens System Settings → Battery |

### Connect Google or Outlook calendars

Notchy reads calendars through macOS, so Google and Microsoft sync (including recurring events and Meet or Teams
links) works by adding your account to the Mac. There's no separate sign-in to Notchy:

1. **Settings → Connections → Calendar accounts** → **Connect Google…** or **Connect Microsoft…** (or ⚙︎ →
   **Add Google, Outlook or Other Calendar Account…**). This opens System Settings → Internet Accounts.
2. Choose **Google**, or **Microsoft Exchange** for Outlook, Microsoft 365, work or school email, sign in and make sure **Calendars** is turned on
3. Choose which calendars appear from the Calendar tab → **Calendars** menu

Work or school Microsoft accounts are run by your organization; if signing in on the Mac is blocked, ask your IT team
to allow the Mac Calendar app. iCloud and other accounts work the same way.

In the Calendar tab, the arrows move a day, week or month at a time, **Today** brings you back, and **Day / Week / Month**
switches the view (Notchy remembers your choice). In Week and Month, click a day to open it.

Tip: in Calendar.app → Settings → Accounts, set *Refresh Calendars* to **Push** or **Every 5 minutes** for faster updates.

### Keep permissions across rebuilds (optional, for developers)

`build.sh` signs ad-hoc by default, so macOS forgets permissions every time you rebuild. To fix that, create a
self-signed code-signing certificate named `Notch Island Dev` once; `build.sh` picks it up automatically.

Either use **Keychain Access → Certificate Assistant → Create a Certificate…** (name `Notch Island Dev`,
type **Code Signing**), or from Terminal:

```bash
cat > /tmp/nid.cnf <<'CNF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=Notch Island Dev
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout /tmp/nid.key -out /tmp/nid.pem -days 7300 -config /tmp/nid.cnf
openssl pkcs12 -export -legacy -inkey /tmp/nid.key -in /tmp/nid.pem -out /tmp/nid.p12 -passout pass:temp -name "Notch Island Dev"
security import /tmp/nid.p12 -k ~/Library/Keychains/login.keychain-db -P temp -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db /tmp/nid.pem  # asks for your password
rm /tmp/nid.key /tmp/nid.p12 /tmp/nid.pem /tmp/nid.cnf
```

After the first build signed this way, grant permissions one last time; they'll stick from then on.

## Releasing

Releases happen when a pull request merges: if `Resources/Info.plist` has a new version, GitHub Actions
([`release.yml`](.github/workflows/release.yml)) tests, builds, signs and publishes it with the notes from
`CHANGELOG.md`. If a release run fails, fix the cause and run **Release app** by hand on `main` from the Actions
tab. One-time setup: export the **Notch Island Dev** certificate from Keychain Access as a `.p12` and run
`./scripts/setup-release-signing.sh path/to/file.p12` (it stores the certificate in a `release` environment only
`main` can use). Every release is checked against the pinned certificate with `./scripts/verify-release-signature.sh`.

**Betas:** add `<key>NotchyBeta</key><true/>` to `Resources/Info.plist` and the release is published as a GitHub
pre-release. Only Developer mode members with **Get beta versions** on are offered it; everyone else's updater skips
pre-releases. Give each beta its own version number, and remove the key for the regular release that follows (a new
version number again).

### Signed & notarized (optional)

Builds from `./build.sh dmg` aren't signed with an Apple Developer ID, so macOS shows *"Apple could not verify…"*
and people have to click **Open Anyway**. For a download that opens with no warnings:

1. Join the [Apple Developer Program](https://developer.apple.com/programs/) ($99/year).
2. Create a **Developer ID Application** certificate: Xcode → Settings → Accounts → your team → Manage Certificates → **+**.
3. Create an [app-specific password](https://account.apple.com) for your Apple Account, then save notarization
   credentials once (you'll be asked for that password):
   ```bash
   xcrun notarytool store-credentials notchy --apple-id "you@example.com" --team-id "YOURTEAMID"
   ```
4. Build, sign, notarize and staple in one step:
   ```bash
   ./build.sh release
   ```
   Then upload `build/Notchy.dmg` to a GitHub release.

Switching from the self-signed build to a Developer ID build changes the app's signature, so existing users are
asked for permissions one more time.

## How it works

| File | Purpose |
| --- | --- |
| `NotchWindowController.swift` | Transparent panel over the notch, notch geometry, mouse pass-through, file-drag detection |
| `NotchViewModel.swift` | Expanded/collapsed state, live-activity priority, tabs, sizes, media-key handling |
| `NotchViews.swift` | Notch shape, collapsed live activities, settings menu, shared components |
| `MinimalNotch.swift` | Notch size (Large, Medium, Small): what shows at each size and the layout numbers (pure, tested) |
| `MinimalClosedViews.swift`, `MinimalOpenViews.swift`, `MinimalSettings.swift`, `NotchViewModel+Minimal.swift` | Medium and Small: the closed notch, the compact open panel, the size picker and checklists in Settings |
| `ExpandedViews.swift` | Expanded tabs: Home, Timer, Shelf |
| `CalendarViews.swift`, `CalendarRange.swift`, `CalendarNavigation.swift` | Calendar tab: Day / Week / Month views, date math, loading and caching the visible range |
| `HomeShortcut.swift` | The Home tab's shortcut button and the actions it can run |
| `HomeControls.swift` | Home's controls: labelled switches and 28 pt fill sliders, shared by the island and Settings → Home's preview |
| `HomeTileKit.swift`, `HomeTileFaces.swift` | What each Home tile shows at each size: pure views fed by plain models, so the island and Settings → Home's preview draw the same tiles; their buttons send `HomeTileAction`s the view model checks and runs |
| `HomeBuilder.swift`, `HomeBuilderPage.swift` | Settings → Home: the Home builder (a draft of the tile layout, saved on Save) and its true-size preview with sample data, laid out like the notch right now (hidden tiles listed with why) |
| `HomeLayoutSet.swift`, `HomeLayoutPicker.swift`, `NotchViewModel+HomeLayouts.swift` | Several named Home layouts (saved, validated, the older single layout moved into "Everyday"), the picker above the builder and Home's layout menu |
| `HomeLayoutIntents.swift` | The Shortcuts action and Focus filter that switch Home's layout; their metadata is made at build time by `scripts/appintents-metadata.sh` |
| `MusicController.swift` | Spotify / Apple Music via distributed notifications + AppleScript |
| `HUDServices.swift` | Volume (CoreAudio), brightness (DisplayServices: change notification, slow poll as backstop), media-key event tap |
| `AppleHUDHandover.swift`, `NotchViewModel+HUDHandover.swift` | With Apple's island: moving aside for its volume and brightness HUD as soon as the change happens (short measurement burst, nothing between changes) |
| `NotificationWatcher.swift` | Reads new entries from Notification Center's local database (read-only) |
| `SystemServices.swift` | Battery (IOKit), Calendar (EventKit), quick toggles, app shelf |
| `BatteryReminders.swift` | Low-battery reminder rules (pure, tested) and turning on Low Power Mode |
| `TimerService.swift`, `FileShelf.swift` | Timer/Pomodoro, file shelf and drop-action helpers |
| `FeatureTabs.swift` | Weather, To-Do, Lyrics, Bluetooth, System, Screen Time, Notifications tabs and drop actions |
| `SportsModels.swift`, `SportsService.swift`, `SportsTab.swift` | Live scores: ESPN parsing and scheduling (pure, tested), the service that fetches only when a followed game matters, the tab and the team picker |
| `WeatherService.swift`, `LyricsService.swift`, `BluetoothService.swift`, `SystemMonitor.swift`, `ScreenTimeTracker.swift`, `TodoStore.swift` | The services behind those tabs |
| `SettingsView.swift` | Settings / first-launch window |
| `AppFocus.swift` | Menu bar and keyboard focus: a regular app with a Dock icon and menu bar only while Settings is open; hands activation and typing back to the app you were using |
| `AssistantService.swift`, `AssistantTab.swift` | The AI tab: conversation, engine choice, attachments, live activity |
| `ChatEngines.swift` | The AI engines (on-device, Claude via T3 Code, Claude API) and the router that picks one |
| `ClaudeCodeEngine.swift` | The Claude Code engine: finds the user's `claude`, runs it with no tools, reads its stream |
| `AssistantActions.swift` | AI actions and look-ups as tools for every engine, validation, Confirm/Undo |
| `VoiceService.swift`, `BriefService.swift` | Hold-to-talk voice input; the daily brief |
| `ClaudeAPI.swift` | Messages API requests, SSE stream parsing, web search, attachments, credentials |
| `AgentsService.swift` | T3 Code agents: `t3` CLI for threads/messages, read-only status and pending requests from T3 Code's database |
| `T3Remote.swift` | Answers T3 Code approvals/questions over T3 Code's local server API with a scoped token |
| `Keychain.swift` | Stores the Claude API key and the T3 Code token |
| `UpdateService.swift` | In-app updates from GitHub Releases, with signature verification; version list, rollback and betas |
| `OldCopies.swift` | After an update, moves older Notchy copies in Applications to the Trash (once per version) |
| `DeveloperMode.swift`, `DeveloperView.swift` | Settings → Developer: members password check, Versions, Leave |
| `Efficiency.swift` | Low-power timers, CPU self-monitoring / efficiency mode, anonymous diagnostics |
| `DemoData.swift` | Sample data for screenshots (`--demo`; nothing saved) |
| `website/` | The Next.js + shadcn/ui website (deployed to GitHub Pages) |

Automation: `notchy://ask?q=…`, `notchy://open?tab=claude`, `notchy://timer?minutes=10`, `notchy://pomodoro`,
`notchy://settings` (handy for Shortcuts or Raycast).

### Tests

```bash
./scripts/test.sh                                              # unit tests (offline, about 20–30 s)
NOTCHY_LIVE_ONDEVICE=1 ./scripts/test.sh                       # + Apple's on-device model
NOTCHY_LIVE_T3_CHAT=1 ./scripts/test.sh                        # + a real chat through T3 Code (your Claude plan)
NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh   # + real Claude API calls (a few cents)
NOTCHY_LIVE_T3=1 ./scripts/test.sh                             # + a round trip to the running T3 Code server
NOTCHY_LIVE_CLAUDE_CLI=1 ./scripts/test.sh                     # + your real `claude` app (a few tokens of your plan)
NOTCHY_LIVE_SPORTS=1 ./scripts/test.sh                         # + ESPN's real scoreboards (no account)
./scripts/motion-check.sh                                      # on-screen motion check (needs ffmpeg + Screen Recording)
```

The suite covers request building, the streaming parser (text, thinking, web search, citations, paused turns,
refusals and fallbacks), attachments, credentials, engine routing, the on-device prompt, the API conversation against
a mocked server, the Claude Code engine against a fake `claude` command, the T3 Code chat engine end to end against a fake `t3` command and database, and T3 Code's
request/response format. A regression net sweeps every screen, tab, notch size and look through every step of the
island's animation; `scripts/motion-check.sh` records the demo around the island and flags the island dropping, jumping or
blinking. More in the [developer docs](https://rishidil.github.io/notchy/docs/).

### Limitations

- **Music:** only Spotify and Apple Music. macOS 15.4+ blocks third-party apps from the system-wide Now Playing API,
  so browser audio (YouTube etc.) can't be shown.
- **Private APIs:** brightness and notification previews use private macOS APIs, which could break in a future macOS update.
- **Macs without a notch** (M1 Air, 13" Pro, iMac, external displays): the island stays invisible until something
  happens (music, a timer, volume…), then appears as a slim pill in the menu bar. Push the cursor to the top center of
  the screen to open it. Prefer a target to click? Turn on **Always show a small Notchy logo to click** in Settings → Features → Notch
  (or right-click the island → *Always Show Small Logo*) for a tiny logo at the top center. Turn off *Show Music & Timer
  in Menu Bar* to show only pop-ups.
- **Screen Time** is tallied by Notchy itself from the moment you turn the tab on (macOS has no public Screen Time API).
- **AI:** the on-device model needs macOS 26 with Apple Intelligence, and it's small (about 4,000 tokens of context, no
  web search). Claude Code answers questions only (no files or web). Claude via T3 Code needs T3 Code running; its chats are saved as T3 Code threads. On-device and API
  chats are kept for the current chat only (nothing is saved after you quit).
- **Privacy:** notification content, screen time and your files never leave your Mac, except what you choose to send
  to Claude. The weather (the Weather tab, or a Weather tile on Home) sends your approximate location to Open-Meteo
  to get the forecast, or the city you pick instead; lyrics lookups send the song title and artist to LRCLIB.
- **Sports** asks ESPN's public scoreboard (`site.api.espn.com`) for the leagues of the teams you follow, and nothing else
  (no account, and nothing about you is sent). Notchy asks only for the schedule every few hours, once at each start
  time, and every 45 seconds or so while a team you follow is playing; it stops when the game ends and while your Mac
  sleeps. With no teams followed it never checks scores; opening **Settings → Features → Sports → Choose Teams…**
  downloads that league's team list, once. Pick teams in **Settings → Features → Sports**; the Sports tab turns
  on when you follow your first team.
