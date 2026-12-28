# Notchy

**[Website](https://rishidil.github.io/notchy/) · [Download](https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg) · [Developer docs](https://rishidil.github.io/notchy/docs/) · [Contributing](CONTRIBUTING.md) · [Design & engineering guide](CLAUDE.md)**

[![CI](https://github.com/rishidil/notchy/actions/workflows/ci.yml/badge.svg)](https://github.com/rishidil/notchy/actions/workflows/ci.yml)

![The AI tab in the notch](website/public/screenshots/claude.webp)

**The AI notch for your Mac.** Notchy turns the notch into a Dynamic Island with AI built in. Ask anything from the
top of your screen (free answers on your Mac, Claude for the hard stuff), drop files on the notch to ask about them,
and answer your coding agents without switching apps. It's free, open source and uses about 0% CPU when nothing's
happening.

Hover the notch to open it. When something's happening, the notch grows a **live activity**: the AI thinking or
searching the web, agents at work, a live game of a team you follow, now playing, timers, charging,
volume and brightness, upcoming meetings and notification previews.

**Contents:** [Download](#download) · [Features](#features) · [Make it yours](#make-it-yours) ·
[AI](#ai-in-the-notch) · [T3 Code agents](#t3-code-agents) · [Calendar](#calendar) ·
[Dynamic Island Macs](#macs-with-apples-dynamic-island) · [Permissions](#permissions) ·
[Privacy and security](#privacy-and-security) · [Updates](#updates) · [Good to know](#good-to-know) ·
[Build from source](#build-from-source)

## Download

### Does it work on my Mac?

Notchy works on any Mac with Apple silicon (M1 or newer) running macOS 14 Sonoma or later, with or without a notch.
Intel Macs aren't supported.

- **MacBook with a notch:** Notchy grows out of the notch.
- **No notch** (an M1 MacBook Air or 13-inch MacBook Pro, an iMac, Mac mini, Mac Studio or an external display):
  Notchy appears as a slim pill at the top center of the screen when something happens. Push the pointer there to
  open it. Prefer something to click? Turn on **Settings → Features → Notch → Always show a small Notchy logo to
  click**.
- **MacBook Pro with Apple's Dynamic Island** (macOS 27): Apple's island shows music, volume, brightness and
  charging, and Notchy sits beside it. See [Macs with Apple's Dynamic Island](#macs-with-apples-dynamic-island).
- **macOS 14 Sonoma and 15 Sequoia:** everything works except the Liquid Glass look and the free answers on your
  Mac, which need macOS 26 (free answers also need Apple Intelligence). Claude works on every version.

### Install (no Terminal needed)

1. **[Download Notchy.dmg](https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg)**
2. Open the downloaded file and drag **Notchy** onto the **Applications** folder.
3. Open **Applications** and double-click **Notchy**. macOS says it *"could not verify"* the app; click **Done**.
   This happens because the app isn't sold through Apple, not because anything is wrong.
4. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *"Notchy was
   blocked"*. Confirm with your password or Touch ID. You only do this once.
5. In the welcome window, pick your tabs, click **Next: Permissions**, then **Allow all**. macOS asks for everything
   your tabs need in one go, so no feature stops to ask later (see [Permissions](#permissions)). Updating from an
   older version? Notchy shows a *"finish setup"* pop-up once that opens the same page.

### Open, close and quit

- **Open:** hover over the notch. On a Mac without a notch, or with a Dynamic Island, push the pointer to the very
  top center of the screen. It closes when the pointer moves away.
- **Touchscreen Mac:** tap the island to open it and swipe up on it to close it (start the swipe outside any list,
  since dragging a list scrolls it). It also closes a few seconds after you stop touching it, or when you tap
  somewhere else, but not while you're typing in it.
- **Settings and Quit:** right-click the island, or click ⚙︎ in the open notch. With Settings open you can also
  choose **Notchy → Quit Notchy** in the menu bar or press ⌘Q.
- **Start with your Mac:** right-click the island and turn on **Launch at login**.

## Features

| | |
| --- | --- |
| **AI** | Ask anything. Quick questions are answered free on your Mac; harder ones go to Claude. Drop files on **Ask AI** to ask about them. [More](#ai-in-the-notch) |
| **AI actions** | "Start a 25-minute focus session", "add milk to my list", "put lunch with Sam on Tuesday at 12:30". The AI sets timers, manages to-dos, adds events and switches Dark Mode or Keep Awake, with Undo. [More](#ai-actions) |
| **Voice** | Hold **Right ⌘** anywhere, speak, let go. [More](#voice) |
| **Daily brief** | The first time you open the notch each morning: meetings, weather, to-dos, timers, what your agents did overnight and the notifications you missed. [More](#daily-brief) |
| **Agents (T3 Code)** | See, prompt and start your [T3 Code](https://t3.codes) agents, and approve actions or answer their questions right in the notch. [More](#t3-code-agents) |
| **Home** | Build your own Home from tiles (music, calendar, weather, timer, to-dos, switches, scores and more), with layouts a Focus can switch. [More](#home) |
| **Now Playing** | Spotify and Apple Music: artwork, an equalizer tinted to the album art, play/pause/skip and a seekable progress bar |
| **Live lyrics** | Synced lyrics for Spotify and Apple Music ([LRCLIB](https://lrclib.net)), optionally under the notch |
| **Calendar** | Your Day, Week or Month, one-click **Join** for Meet, Zoom and Teams, with Google and Outlook calendars. [More](#calendar) |
| **Timer & Pomodoro** | Presets, custom timers and focus/break cycles that count down in the notch |
| **Sports** | Live scores for the teams you follow: NFL, NBA, MLB, NHL, WNBA, college football and basketball, soccer (Premier League, La Liga, Bundesliga, Serie A, Ligue 1, MLS, Champions League), Formula 1 and cricket. A one-line live activity while your team plays ("BOS 3 – 2 NYR · 2nd 12:41"), an optional pop-up when they score, and today's games in their own tab. Pick teams in **Settings → Features → Sports → Choose teams…** |
| **Weather** | Current conditions, hourly and daily forecast for where you are or a city you choose ([Open-Meteo](https://open-meteo.com), no account) |
| **To-do** | A quick task list. Tap the flag on a to-do (or in the add field, before you press Return) to mark it Low, Medium or High, and the important ones rise to the top |
| **Notifications** | New notifications pop up in the notch, once each, even if an app re-sends them. Right-click one to mute that app; move past one into the notch to open it. Recent ones stay in their own tab |
| **Volume & brightness** | Bars pop out of the notch. Optionally replaces Apple's pop-up (**Settings → Features → Notch → Replace Apple's volume & brightness pop-up**; on Macs with a Dynamic Island, Apple's island shows these instead) |
| **Battery** | A charging animation when you plug in and the battery level in the header. Unplugged, a reminder pops up at 20% and 10%; click it to turn on Low Power Mode (turn reminders off in **Settings → Features → Battery → Battery reminders**) |
| **Bluetooth** | Connected devices with battery levels (AirPods, Magic Keyboard, Magic Mouse…), connect and disconnect, and a pop-up when one connects (once per device every ten minutes, so a device that drops and rejoins doesn't keep popping up) |
| **Files** | Drag files onto the notch from any tab (on a Mac with a Dynamic Island, drag them toward the camera and the choices open), then let go on ask AI, keep on the shelf, AirDrop, compress, copy path or email. The **file shelf** holds them until you drag them out |
| **Quick toggles** | Dark Mode, Keep Awake (uses [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) if installed; right-click for durations), Mute, Screenshot, Sleep display |
| **App shelf** | Your favorite apps one click away (`+` to add, right-click to remove) |
| **System monitor** | CPU, memory, network and disk with live graphs |
| **Screen Time** | Today's usage and top apps, tracked privately on your Mac |
| **Automatic updates** | Notchy updates itself in a few seconds. [More](#updates) |

## Make it yours

A Settings window opens on first launch. Reopen it any time from ⚙︎ → **Settings…**. While Settings is open, Notchy
shows in the Dock and the menu bar with its own menus, so copy, paste and ⌘W work as usual. Close it and Notchy hands
the menu bar and keyboard back to the app you were using.

- **Settings → Tabs:** which tabs your notch shows, and in what order.
- **Settings → Home:** what Home shows ([Home](#home)).
- **Settings → Notch size:** Large, Medium or Small ([Notch size](#notch-size)).
- **Settings → Features:** fine-tune each feature, including the [look](#look-black-or-liquid-glass) and the
  [tab buttons](#switching-tabs).
- **Settings → Connections:** AI, T3 Code, calendar accounts, music and more.
- **Settings → Permissions:** everything Notchy may ask for, in one place ([Permissions](#permissions)).

### Home

Pick what Home shows in **Settings → Home**, or click **Edit** on Home.

- **Tiles:** drag tiles like now playing, calendar, weather, timer, to-dos, agents, switches, volume, brightness,
  apps, Ask AI, battery and scores onto a true-size preview. Choose each tile's size (Small, Medium, Large, Wide or
  Tall; the builder says what each size adds), reorder them (drag, or **Move earlier** / **Move later**) and click
  **Save**. **Revert** throws away unsaved changes and **Reset to default** brings back the tiles Home came with.
- **Switches and apps:** click the switches row or the apps tile to choose what's in it and in what order. Drop a
  switch tile on the switches row to add it to the row, or drag a switch out to give it a tile of its own. A Medium
  switches row holds 3 (Keep Awake, Mute and Dark Mode unless you pick others); Wide holds all five.
- **No empty cards:** tiles with nothing to show hide on their own (turn that off per tile), and the preview lists
  them with the reason. Calendar hides on a free day or says you're free, an idle timer offers one-click starts and
  To-dos says "All done". Small tiles are one click: play, start your last timer, flip a switch or open the tab.
- **Layouts:** keep up to 8 named layouts (pick one at the top of **Settings → Home**: add, duplicate, rename,
  delete, **Use on Home**). Switch from the layout name next to **Edit** on Home, let a Focus switch them
  (**System Settings → Focus →** a Focus **→ Add Filter → Notchy**), or use the **Set Notchy Home layout** action in
  Shortcuts. The apps tile's apps are the same in every layout.
- **Shortcut button:** one button next to the quick toggles does what you choose in **Settings → Features → Home →
  Shortcut button**: ask AI (the default), talk to AI, start a focus timer, add a to-do or show today's brief.

Weather, agents and scores tiles work even with their tab off. Home tiles show at the Large notch size
(**Settings → Home** offers **Switch to Large**).

### Notch size

**Settings → Notch size** has three sizes. **Large** is the classic notch and uses your tabs from
**Settings → Tabs**. **Medium** and **Small** are rebuilt for people who want less.

| | Closed notch | Open panel |
| --- | --- | --- |
| **Large** | Icons plus a line of text under the notch | Every tab you turned on |
| **Medium** | A slim icon and a short number or word beside the notch; one slim line underneath only for notifications, pop-ups, scores and what you're saying | Narrower and denser: the tabs you pick, plus a compact Home and Timer |
| **Small** | Barely wider than the notch: icons, dots and numbers only (a ring for the timer, a dot when an agent works or needs you). A short pop-up (like "Path copied") or "Timer finished" gets a slim line of text | A small single column with only the tabs you pick: Home, AI, Calendar, Timer, To-do, Agents, Notifications, Sports |

For Medium and Small, the **Show in Medium** and **Show in Small** lists let you tick which live activities appear
in the closed notch (timer, an agent needs you, agents working or done, AI answering, a meeting about to start, music,
live scores, notifications, battery and charging, devices connecting, volume and brightness, updates and notices)
and which tabs appear in the open panel, in the order set in **Settings → Tabs**.

- Small starts with the timer, agents that need you, the AI answering, meetings, music and updates. Medium adds
  agents at work, notifications and battery.
- Medium and Small follow Large for the AI tab until you change that size's own tabs; after that, each keeps its
  own choice. With AI off at a size, hold-to-talk stops there too, and a link or question that needs the AI tells
  you it's off.
- Some things always show: what you're saying while you hold the talk key, short confirmations of what you just
  did ("Path copied", "Low Power Mode is on"), and volume and brightness while Notchy replaces Apple's pop-up.
- Activities that need a tab (agents, scores) turn that tab on for you.

Switching size animates, and your choices are saved.

### Look: Black or Liquid Glass

Choose **Settings → Features → Notch → Look**. **Black** (the default) matches the camera notch. **Liquid Glass**
(macOS 26 or later) lets your wallpaper show through the open notch and pop-ups (and, on Macs without a Dynamic
Island, the volume and brightness bars). The strip around the camera and the closed notch stay black, so the notch
still looks like one piece. If **System Settings → Accessibility → Display → Reduce transparency** is on, the notch
stays black.

### Switching tabs

- **Click or tap** a tab button. With a trackpad, swipe sideways with two fingers anywhere over the open island.
  Everything inside a tab scrolls up and down (on Bluetooth, scrolling moves through your devices).
- **Bigger buttons:** choose **Settings → Features → Notch → Tab buttons → Large**. Large buttons are easier to see
  and click, and you can slide across them and lift on the one you want (lift outside the row to cancel). If they
  don't all fit beside the notch, they get a row of their own. **Automatic** (the default) uses Large on a MacBook
  Pro with a Dynamic Island and Standard on other Macs. Medium and Small keep their own smaller buttons, except
  with a Dynamic Island.

## AI in the notch

The **AI** tab answers questions from the top of your screen with four engines. Use whichever you have; you don't
need all of them.

| Engine | Cost | Best for | Setup |
| --- | --- | --- | --- |
| **On your Mac** (Apple's built-in model) | Free | Quick questions, rewording, short text files. Private and works offline | macOS 26 with Apple Intelligence turned on. Nothing else |
| **Claude Code** (your own `claude` app) | Whatever you signed in to Claude Code with: usually your Claude plan, or a Console (pay-as-you-go) account | Quick questions without T3 Code. Answers questions only: no files, no web | [Claude Code](https://claude.com/product/claude-code) installed and signed in (run `claude` in Terminal once). Notchy finds it by itself |
| **Claude via T3 Code** | Your Claude plan (no API credits) | Files, harder questions, web lookups | [T3 Code](https://t3.codes) installed, with Claude signed in |
| **Claude API** | Pay per use, billed by Anthropic | The same, plus web search with sources | An API key from [platform.claude.com](https://platform.claude.com/settings/keys) (or an `ant auth login` sign-in) |

**Automatic** (the default) sends short questions to Apple's model and files or bigger questions to Claude (Claude
Code first, then T3 Code, then the API; files go to T3 Code or the API, because Claude Code can't open them). Under
an answer from Apple's model, **Ask Claude instead** asks Claude. To always use one engine, pick it in
**Settings → Connections → AI** or in the menu next to the tab title.

- **Ask anything.** Type and press Return. Answers stream in; right-click one to copy it. **New chat** starts over.
- **Ask about files.** Drop files on **Ask AI**. They appear as chips above the text box; ask your question, or just
  press Return for a summary. Claude reads images, PDFs, text and code files, and folders (it gets a list of what's
  inside). Apple's model reads short text files only.
- **Keep working.** Move away and the closed notch shows *"Claude is searching the web · …"* and then the answer as
  it streams; a pop-up tells you when it's done.
- **Models:** Claude via T3 Code and the Claude API use Claude Sonnet 5.5 by default, with Opus 5.5 and Haiku 5.5 in
  Settings. Claude Code uses the model set in Claude Code.
- **From Shortcuts or Raycast:** `notchy://ask?q=What%27s%20a%20good%20name%20for%20a%20cat` opens the AI tab with
  the question filled in. You press Return to send it.

### Connecting Claude

- **Claude Code:** if the `claude` command is installed (`~/.local/bin`, `~/.claude/local`, Homebrew or anywhere on
  your PATH), **Settings → Connections → AI** shows *Claude Code: Found* with **Use Claude Code for Claude
  questions** (on by default). Notchy uses the account you signed into it with and only lets it answer
  ([how](#privacy-and-security)). Not signed in? Open Terminal and run `claude` once. Notchy can't tell you're
  signed out until a question fails, so that question goes to the next engine you've set up, with a note saying how
  to fix Claude Code; until you sign in, Automatic skips it, and **Refresh** in Settings tries again. Notchy looks
  for `claude` once, when you open **Settings → Connections**, and after an error, never in the background.
- **Claude via T3 Code:** each chat becomes a thread in a **"Notchy"** project in T3 Code, so you can reopen or
  continue it there (and on your phone with T3 Connect). It's kept out of Notchy's Agents tab. Files you drop on
  **Ask AI** are copied into `~/Library/Application Support/Notchy/Chats/files` so Claude can read them. If Claude
  needs an approval mid-answer, it shows up right in the chat.
- **Claude API:** paste a key in **Settings → Connections → AI → API key and options** and click **Save**. It's
  checked straight away and stored in your keychain. An `ant auth login` sign-in or `ANTHROPIC_API_KEY` is picked up
  automatically. Max, Ultra and Team plans include monthly API credits you can link to your Console account
  ([details](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers)).

Why no "Sign in with Claude"? Anthropic doesn't allow other apps to offer Claude.ai login or use subscription
credentials on your behalf. The Claude Code you signed into yourself (directly, or inside T3 Code), or your own API
key, are the supported routes.

### AI actions

Ask the AI to do things and it does them:

- **Timers & focus:** "set a timer for 12 minutes", "start a Pomodoro", "stop the timer"
- **To-dos:** "add call the bank to my list", "add pay rent, high priority", "check off the bank"
- **Calendar:** "put dentist on Friday at 3pm for an hour" (adds it to your default calendar)
- **Mac:** "turn on Dark Mode", "keep my Mac awake for 2 hours"
- **Look-ups:** "what's on my calendar tomorrow?", "what's left on my list?", "will it rain?", "brief me"
  (look-ups work with Apple's model and the Claude API)

Every action shows up in the chat with **Undo**. By default the AI acts right away. To get a **Confirm** button
instead, turn on **Ask before acting** in **Settings → Connections → AI actions, voice & daily brief**, or turn
actions off there. Some requests always ask first ([why](#privacy-and-security)).

### Voice

Hold **Right ⌘** anywhere, say your question, and let go. Change the key to Right ⌥ (or turn it off) in
**Settings → Connections → AI actions, voice & daily brief → Talk to the notch**. The closed notch shows what you
said as you speak, and the answer arrives like any other. The AI tab also has a mic button.

Speech is turned into text by Apple, on your Mac for languages that support it (otherwise Apple's speech service, as
with dictation). Notchy watches only for that one key, never your typing. The microphone is on while you hold the
key, or after you click the mic or a Talk to AI button, until you click again or 60 seconds pass.

No microphone, as on a Mac mini with nothing plugged in? The mic button hides and the talk key says "No microphone".
Plug one in (a USB mic, a headset or AirPods) and voice comes back on its own.

### Daily brief

The first time you open the notch each morning (after 5am), Home shows a short brief: today's meetings with a
**Join** button, the weather, open to-dos and timers, which T3 Code agents finished, failed or are waiting since last
night, and how many notifications you missed. It's put together entirely on your Mac. Apple's model writes the
one-line summary, and Notchy drops it if it mentions anything your brief doesn't have; then, or without Apple
Intelligence, a plain summary is used instead.

Dismiss it with ✕, bring it back with **Brief me** in the AI tab, or turn off **Show a daily brief each morning** in
**Settings → Connections → AI actions, voice & daily brief**.

## T3 Code agents

See your [T3 Code](https://t3.codes) coding agents in the notch, and answer them without switching apps.

1. **Install T3 Code** and open it once. That installs the `t3` command Notchy uses (`~/.local/bin/t3`). If it's
   missing, open T3 Code again, or run `t3 install` from T3 Code's terminal.
2. **Add your projects in T3 Code** as usual.
3. **Turn on the tab:** **Settings → Tabs** → switch on **Agents (T3 Code)** (or **Settings → Connections → T3 Code
   agents → Turn on the Agents tab**).
4. Check **Settings → Connections → T3 Code agents**: it should say *Connected* and list your projects. If a
   project is missing, click **Add folder…** and choose its folder.

What you get:

- **Agents tab:** every thread across your projects, sorted by *Waiting for you*, *Working*, *Done* (not yet
  reviewed), then the rest. Click one to see its latest replies and send a message; a busy agent gets it as its next
  turn. **+ New** starts an agent in any project. **Open in T3 Code** jumps to the project in the desktop app.
- **Sub-agents:** helpers an agent starts show under the same project, marked *sub-agent*, and count like any other
  agent. They pop up only when they need you. To tell one something else, reply to the agent that started it.
- **Approve and answer in the notch:** when an agent asks to run a command or change files, its request appears
  with **Approve**, **Approve for this session** and **Decline**. When it asks a question, pick an option (or type your
  own answer) and it carries on. **Review in T3 Code** is always there if you'd rather decide in the app.
- **Live activity:** while agents run, a small green dot sits beside the notch (with a count if several are
  working). When one needs you, the notch drops down for a moment (*"T3 has a question for you · Migrate the users
  table"*), then the dot turns orange. Click it to open that request. Prefer a full line under the notch
  (*"Fix the login bug · Working · 3m"*)? Turn off **Settings → Features → Notch → Keep agents small while they
  work** (not shown on Macs with a Dynamic Island, where agents always stay small).
- **Pop-ups** when an agent finishes, needs an approval or has a question. Click one to open that thread.

The first time you approve or answer from the notch, Notchy asks T3 Code for its own limited access
([details](#privacy-and-security)). Disconnect any time in **Settings → Connections → T3 Code agents →
Disconnect**. If a T3 Code update changes how it stores threads, Notchy falls back to T3 Code's own commands
automatically.

## Calendar

The Calendar tab shows your **Day**, **Week** or **Month** (Notchy remembers your choice). The arrows move a day,
week or month at a time, **Today** brings you back, and in Week and Month you click a day to open it. Meet, Zoom and
Teams links get a one-click **Join**.

### Google and Outlook calendars

Notchy reads calendars through macOS, so you add your account to the Mac once. There's no separate sign-in to
Notchy, and recurring events and Meet or Teams links work.

1. **Settings → Connections → Calendar accounts** → **Connect Google…** or **Connect Microsoft…** (or ⚙︎ → **Add a
   Google, Outlook or other calendar account…**). This opens **System Settings → Internet Accounts**.
2. Choose **Google**, or **Microsoft Exchange** for Outlook, Microsoft 365, or work or school email. Sign in and make
   sure **Calendars** is turned on.
3. Choose which calendars appear from the Calendar tab's **Calendars** menu.

Work or school Microsoft accounts are run by your organization. If signing in on the Mac is blocked, ask your IT
team to allow the Mac Calendar app. iCloud and other accounts work the same way.

Tip: in **Calendar → Settings → Accounts**, set *Refresh Calendars* to **Push** or **Every 5 minutes** for faster
updates.

## Macs with Apple's Dynamic Island

Notchy recognizes the [14-inch and 16-inch MacBook Pro with PROLED XDR](https://support.apple.com/en-us/108052)
by itself and sits beside Apple's island on the built-in screen, even if another display has focus. Close the lid
and it uses the regular external display layout.

- **Open it with a finger:** tap the laptop icon in the menu bar. It stays open until you tap that button again or
  tap somewhere else. To hide the button, turn off **Settings → Features → Notch → Show Notchy in the menu bar**.
- **Open it with a pointer:** push to the very top center of the screen, even during a Live Activity, or to the top
  edge on either side of the island. Click Apple's activity itself to use Apple's controls.
- **Tabs** use the large buttons ([Switching tabs](#switching-tabs)) and share a rounded black panel with the
  compact island. If Apple shows a larger card, like Now Playing, the whole panel moves below it.
- **Live activities** (agents at work, the AI answering, live scores) sit right beside Apple's island in one black
  capsule as tall as Apple's pill: an icon on the left and a dot, count or score on the right. Hover or click to see
  the details. Only notifications, pop-ups, "Timer finished", what you're saying and the lyric you asked for get a
  slim line of text under it. Medium and Small panels open below Apple's island.
- **Apple shows its own:** music, volume and brightness, and AirPods or Beats connecting. Notchy hides its own
  pop-ups for those, so nothing shows twice. Other devices (keyboards, mice, speakers) and call banners still get
  Notchy's pop-up.
- **Volume and brightness:** Notchy moves aside the moment Apple's island grows to show them, and slides back as
  soon as it shrinks, even with Notchy open. If you've already allowed Accessibility (for hold-to-talk, say), Notchy
  reacts to the key itself, even at full volume or brightness. It never asks for Accessibility just for this.
- **Wrong detection?** On a MacBook running macOS 27 or later, choose **Settings → Features → Notch → Dynamic
  Island → On** or **Off**. **Automatic** resets it. Changes take effect right away.

Notchy finds where macOS draws the island without clicking anything or recording your screen; if macOS doesn't say,
it estimates the size. If something overlaps, right-click Notchy, choose **Copy diagnostics** and paste it into an
issue. The Dynamic Island lines include the detection method, display number and window sizes and positions,
without window titles or contents.

## Permissions

Set them all up once with **Settings → Permissions → Allow all** (the welcome window ends there). Anything you skip
is asked the first time a feature needs it. Full Disk Access is the only one you turn on in System Settings yourself:
click the button, then turn on Notchy in the list (use `+` to add it if it's missing). Accessibility shows Apple's
own prompt.

| Permission | What it's for | When it's needed |
| --- | --- | --- |
| **Calendar** | Your meetings (including Google and Outlook calendars), the daily brief, and events the AI adds | With the Calendar, Home or AI tab on |
| **Microphone** | Voice: only while you hold the talk key | With the AI tab on, a talk key set and a microphone connected |
| **Speech Recognition** | Turns what you say into text, on your Mac | Same as Microphone |
| **Location** | Weather where you are. Your rough location goes to Open-Meteo for the forecast. Or pick a city in **Settings → Features → Weather → Choose a city**; when Notchy can't find you, the Weather tab's **Choose a city** opens the same search | With the Weather tab or a Weather tile on Home |
| **Bluetooth** | Lists your devices and their battery levels, and tells you when one connects | With the Bluetooth tab on, or Devices connecting on at Medium or Small. Also asked by **Allow Bluetooth** in the tab |
| **Accessibility** | The hold-to-talk key, and replacing Apple's volume & brightness pop-up | With a talk key set, or the replacement on (not on Macs with a Dynamic Island) |
| **Full Disk Access** | Notification previews and history (read-only) | For notification previews. Also from ⚙︎ → **Turn on notification previews…** |
| **Automation** | Controls Spotify, Music, Dark Mode and Amphetamine | Always. Music and Spotify are asked only while they're open |

Two more things aren't permissions, so they aren't in **Allow all**:

- **Free answers on your Mac** need Apple Intelligence turned on (macOS 26 or later) in **System Settings → Apple
  Intelligence & Siri**. **Claude** needs Claude Code or T3 Code signed in to Claude, or an API key
  ([Connecting Claude](#connecting-claude)).
- **Low Power Mode** from the battery reminder asks for your Mac password each time you click the reminder to turn
  it on. If you cancel, Notchy opens **System Settings → Battery**.

## Privacy and security

Nothing you didn't ask for leaves your Mac, and nothing you didn't type can make Notchy act.

**What leaves your Mac, and only when you use it:**

- **Claude:** what you type into the AI tab, the files you drop on **Ask AI**, and anything it looks up on your Mac
  to answer (like your to-dos or calendar) go to Anthropic. Answers from Apple's model never leave your Mac.
- **Weather:** your rough location (or the city you picked) goes to Open-Meteo.
- **Lyrics:** the song title and artist go to LRCLIB.
- **Sports:** Notchy asks ESPN's public scoreboard (`site.api.espn.com`) for the leagues of the teams you follow,
  with no account and nothing about you. It asks for the schedule every few hours, once at each start time, and
  every 45 seconds or so while your team plays, and stops when the game ends and while your Mac sleeps. With no teams
  followed it never checks; **Choose teams…** downloads that league's team list once.
- **Updates:** Notchy checks GitHub for new versions.

Notification content, screen time, your files and the shelf never leave your Mac unless you send them to Claude.
T3 Code runs on your Mac: Notchy talks only to it, reading its local thread database read-only.

**Safeguards:**

- **Links can't make the AI act.** `notchy://ask` only fills in the question; you press Return to send it. Text from
  a link never goes to Claude via T3 Code, and any action it leads to needs your **Confirm**.
- **Outside content can't either.** When files you dropped, web pages Claude read, a `notchy://` link, a reply from
  T3 Code or Claude Code, or calendar events and synced to-dos the AI looked up (anyone can send you an invite) are
  involved, AI actions become proposals you confirm.
- **Claude Code can only talk.** Notchy runs your `claude` with every tool off (no commands, files, web or MCP
  servers), in an empty folder, with your question sent through standard input and nothing saved to its history.
  It stops the run if Claude Code reports a tool that could act. Your own Claude Code settings and hooks aren't
  loaded (a hook your company manages for everyone still applies). Notchy removes `ANTHROPIC_API_KEY`,
  `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX` and `CLAUDE_CODE_USE_FOUNDRY` from its
  environment, so Claude Code uses its own sign-in. Notchy never reads or stores that sign-in.
- **Claude via T3 Code asks first.** Notchy's chats run in T3 Code's *approval-required* mode, so Claude asks before
  running a command or changing a file. If that mode isn't available, Notchy won't start the chat rather than fall
  back to full access.
- **Model output is checked.** Action details are validated (ranges, lengths, dates) before anything runs, and
  links in answers open only web and email addresses (never `file://`, `notchy://` or other apps).
- **Secrets stay in your keychain.** That includes the Claude API key and the T3 Code token. Notchy gets the token
  from T3 Code (`t3 auth session issue`) the first time you answer an agent from the notch. It can only read and
  operate threads, expires after 30 days, is sent only to T3 Code on your Mac, and you can revoke it in **Settings →
  Connections → T3 Code agents → Disconnect**.
- **Shortcuts and Focus can only switch layouts.** They pick one of your own saved Home layouts and can't add,
  change or delete one. No link or website can switch it.
- **Updates are verified.** Every version is installed only if it's signed with the same certificate as the app
  you're running.
- **Your keyboard comes back.** The island takes typing only while it's open on a tab with a text field (AI, To-do,
  Agents), and gives it back as soon as it closes. Notchy comes to the front only for something of its own:
  Settings, a file picker or AirDrop.

Found a security problem? Please open an issue on GitHub.

## Updates

Notchy updates itself. It checks GitHub at launch and every 12 hours, shows *"Notchy 1.x is available"* in the
notch, and updates in a few seconds when you click it. Turn this off with **Settings → About → Check for updates
automatically**. Coming from 1.2.1 or earlier? Download the latest version once from the website; after that,
updates are automatic.

- **Everything carries over:** your settings, your saved Claude API key and T3 Code sign-in (in your keychain), and
  the permissions you gave. Every version is signed with the same certificate, which is how macOS knows it's the
  same app.
- **Keep Notchy in Applications:** opened straight from Downloads or from its disk image, Notchy can't replace
  itself, so an update asks you to drag it into Applications and open it from there first.
- **Old copies are cleaned up:** after an update, an older Notchy left directly in Applications (such as
  "Notchy 2.app") moves to the Trash, and a pop-up tells you. Drag it out of the Trash to undo. Backups in a
  subfolder, and copies elsewhere, are never touched.

### Developer mode (early testers)

**Settings → Developer** is a members area for people helping build Notchy. Ask the Notchy team for the password.
Members can go back to any earlier version in **Versions** (Notchy reopens on it and pauses automatic updates until
you press **Resume updates**), and turn on **Get beta versions** to get betas as regular updates. Leave any time from
the same page: betas turn off and automatic updates turn back on.

The password keeps this area out of everyday users' way; it isn't a security boundary (Notchy is open source and
nothing in Developer mode can harm your Mac). Only a salted hash of it is in the code. To change it, run
`./scripts/developer-password.sh` and paste the two lines it prints into `DeveloperMode.swift`.

## Good to know

- **Light on your Mac:** about 1–3% CPU with music playing on an M-series Mac, and close to nothing when idle. It
  pauses background work while the display is asleep or the Mac is locked. If it ever averages over 10% CPU, or your
  Mac is in Low Power Mode, it switches to **efficiency mode** and halves its background work (**Settings → About →
  Efficiency mode**).
- **Seeing high CPU or a problem?** Right-click the island → **Copy diagnostics** and paste it into an issue. It
  lists your Mac model, displays, which features are on and the CPU history, with no names, titles or personal data.
- **Music:** only Spotify and Apple Music. Since macOS 15.4, other apps can't read what's playing system-wide, so
  browser audio (YouTube and so on) can't be shown.
- **Macs without a notch:** the island stays hidden until something happens. To show only pop-ups there, turn off
  **Settings → Features → Notch → Show music & timer in the menu bar**.
- **Screen Time** is counted by Notchy itself from the moment you turn the tab on (macOS has no public Screen Time
  API).
- **AI:** Apple's model is small (about 4,000 tokens of context, no web search). Claude Code answers questions only
  (no files or web). Claude via T3 Code needs T3 Code running, and its chats are saved as T3 Code threads. Chats with
  Apple's model and the Claude API last until you quit.
- **Brightness and notification previews** use private macOS features, which a future macOS update could break.

## Build from source

Requires an Apple silicon Mac with macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/rishidil/notchy.git
cd notchy
./build.sh install     # builds, copies to /Applications and launches
```

Other commands: `./build.sh` (just build into `build/`), `./build.sh run` (build and relaunch from `build/`) and
`./build.sh dmg` (make the installer disk image). Plain `swift build` builds the executable alone.

**SDKs:** with only the Command Line Tools, the macOS 27.3 SDK can't compile SwiftUI's `@State` (its macro plugin
comes with Xcode), so `./build.sh` and `./scripts/test.sh` use the newest installed SDK that can and say so. With
Xcode and the macOS 27.3 SDK or newer, `./build.sh` also embeds and signs a WidgetKit extension. The app still runs
on macOS 14 and later.

**Apple's Live Activities (source builds only):** the download doesn't include this yet. A build with the macOS
27.3 SDK can show a timer, AI progress or agent counts inside Apple's island on macOS 27.3 or later, one at a time
with timers first, and never prompts, answers or thread titles. Open the activity to go to the matching tab. Apple
decides which apps share the island; while one is showing there, Notchy hides its own copy. If macOS needs Notchy in
front, right-click Notchy and choose **Show in Dynamic Island**. If Live Activities are unavailable or dismissed, or
macOS stops responding, Notchy shows its usual status beside the island (so both may briefly show).

### Keep permissions across rebuilds (optional)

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
a mocked server, the Claude Code engine against a fake `claude` command, the T3 Code chat engine end to end against a
fake `t3` command and database, and T3 Code's request/response format. A regression net sweeps every screen, tab,
notch size and look through every step of the island's animation; `scripts/motion-check.sh` records the demo around
the island and flags the island dropping, jumping or blinking. More in the
[developer docs](https://rishidil.github.io/notchy/docs/).

### How it works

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
| `AppleHUDHandover.swift`, `NotchViewModel+HUDHandover.swift` | With Apple's island: moving aside for its volume and brightness HUD, charging pill and AirPods card as soon as the change happens (short measurement burst, nothing between changes) |
| `NotificationWatcher.swift` | Reads new entries from Notification Center's local database (read-only) when a file event says it changed; nothing runs while it's off or the display sleeps |
| `SystemServices.swift` | Battery (IOKit), Calendar (EventKit), quick toggles, app shelf |
| `BatteryReminders.swift` | Low-battery reminder rules (pure, tested) and turning on Low Power Mode |
| `TimerService.swift`, `FileShelf.swift` | Timer/Pomodoro, file shelf and drop-action helpers |
| `FeatureTabs.swift` | Weather, To-do, Lyrics, Bluetooth, System, Screen Time, Notifications tabs and drop actions |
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

### Releasing

Releases happen when a pull request merges: if `Resources/Info.plist` has a new version, GitHub Actions
([`release.yml`](.github/workflows/release.yml)) tests, builds, signs and publishes it with the notes from
`CHANGELOG.md`. If a release run fails, fix the cause and run **Release app** by hand on `main` from the Actions
tab. One-time setup: export the **Notch Island Dev** certificate from Keychain Access as a `.p12` and run
`./scripts/setup-release-signing.sh path/to/file.p12` (it stores the certificate in a `release` environment only
`main` can use). Every release is checked against the pinned certificate with `./scripts/verify-release-signature.sh`.

**Betas:** add `<key>NotchyBeta</key><true/>` to `Resources/Info.plist` and the release is published as a GitHub
pre-release. Only Developer mode members with **Get beta versions** on are offered it; everyone else's updater skips
pre-releases. Raising `LSMinimumSystemVersion` is safe: the release notes carry a hidden minimum-macOS line, and the
updater never offers or installs a version the Mac's macOS can't run. Give each beta its own version number, and remove the key for the regular release that follows (a new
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
