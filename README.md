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
| 🎙️ **Voice** | Hold **Right ⌘** anywhere, speak, let go. Speech is turned into text on your Mac |
| ☀️ **Daily brief** | The first time you open the notch each morning: meetings, weather, to-dos and timers, what your agents did overnight and the notifications you missed |
| ✨ **Agents (T3 Code)** | See, prompt and start your [T3 Code](https://t3.codes) agents, and **approve actions or answer their questions right in the notch**. Live activity while they work, alerts when one finishes or needs you |
| 🎵 **Now Playing** | Spotify & Apple Music: artwork, equalizer tinted to the album art, play/pause/skip, seekable progress |
| 🔊 **Volume & brightness HUD** | Bars pop out of the notch. Optionally replaces the system HUD entirely (on Macs with a Dynamic Island, Apple's island shows these instead) |
| 🔔 **Notification previews** | New notifications appear in the notch, once each, even if an app re-sends them (right-click to mute an app). Move past one into the notch to open it right away |
| 📅 **Calendar** | Browse your **Day, Week or Month** with previous/next buttons and **Today**, tap a day to open it, one-click **Join** for Meet/Zoom/Teams links, works with **Google Calendar** |
| ⏱ **Timer & Pomodoro** | Presets, custom timers and focus/break cycles that count down in the notch |
| 🏟 **Sports** | Live scores for the teams you follow: NFL, NBA, MLB, NHL, WNBA, college football and basketball, soccer (Premier League, La Liga, Bundesliga, Serie A, Ligue 1, MLS, Champions League), Formula 1 and cricket. A one-line live activity while your team plays ("BOS 3 – 2 NYR · 2nd 12:41"), an optional pop-up when they score, and today's games in their own tab. Scores come from ESPN's public scoreboard, no account |
| 🌤 **Weather** | Current conditions, hourly and daily forecast for where you are or a city you choose ([Open-Meteo](https://open-meteo.com), no account) |
| ✅ **To-Do** | A quick task list in the notch. Flag a to-do as High, Medium or Low and the important ones rise to the top. Optionally in sync with **Google Tasks** |
| 🎤 **Live lyrics** | Synced lyrics for Spotify & Apple Music ([LRCLIB](https://lrclib.net)), optionally under the notch |
| 🎧 **Bluetooth** | Connected devices with battery levels (AirPods, Magic Keyboard/Mouse…), connect/disconnect, pop-up on connect |
| 📊 **System monitor** | CPU, memory, network and disk with live graphs |
| ⏳ **Screen Time** | Today's usage and top apps, tracked privately on your Mac |
| 🔔 **Notification history** | Recent notifications in their own tab |
| ⬆️ **Automatic updates** | Notchy checks for new versions and updates itself in a few seconds |
| 👆 **Swipe between tabs** | Swipe sideways with two fingers anywhere over the open island to switch tabs. Everything inside a tab scrolls up and down. On Bluetooth, scroll up and down to move through your devices |
| 🪄 **Drop actions** | Drag files onto the notch from any tab: ask AI, keep on shelf, AirDrop, compress, copy path or email |
| 📥 **File shelf** | Hold dropped files, drag them out anywhere later, or AirDrop them |
| ⚡ **Quick toggles** | Dark Mode, Keep Awake (uses [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) if installed; right-click for durations), Mute, Screenshot, Sleep Display |
| 👉 **Shortcut button** | One button on Home, next to the quick toggles, that does what you choose in **Settings → Features → Home → Shortcut button**: ask AI (the default), talk to AI, start a focus timer, add a to-do or show today's brief |
| 🚀 **App shelf** | Your favorite apps one click away (`+` to add, right-click to remove) |
| 🔋 **Battery** | Charging animation when you plug in, battery level in the header. When you're not plugged in, a reminder pops up at 20% and again at 10%; click it to turn on Low Power Mode (on Macs with a battery, turn the reminders off in **Settings → Features → Battery reminders**) |

**Make it yours:** a Settings window opens on first launch so you can choose which tabs your notch shows and in what
order, toggle features, and grant only the permissions you need. Reopen it from ⚙︎ → **Settings…**.

### MacBook Pro with a Dynamic Island

On the MacBook Pro with a PROLED XDR display, Notchy works alongside Apple's Dynamic Island:

- Push the pointer to the top center of the screen to open Notchy. Its tabs sit on either side of Apple's island,
  and it's only as wide and as tall as it needs to be (Home is a single column, without a second Now Playing).
- When Apple's island grows (an open Now Playing, a call), Notchy's tabs and content slide down to start just below
  it, and move back up when it shrinks.
- Notchy's live activities (timers, agents, AI, pop-ups) appear on either side of Apple's island and make room
  when it grows (for example while music plays).
- Apple's island keeps showing music, volume and brightness, so Notchy doesn't show them a second time.

If a newer Mac with a Dynamic Island isn't recognized yet, run
`defaults write dev.notchisland.app dynamicIsland -string on` and restart Notchy (`-string off` turns it off again).
**Copy Diagnostics** (right-click the island) includes the positions and sizes of the windows at the top of the
screen (no app names or titles), which helps us support new models.

## Download (no Terminal needed)

Works on any Mac with Apple silicon (M1 or newer) running macOS 14 Sonoma or later, with or without a notch.

1. **[Download Notchy.dmg](https://github.com/rishidil/notchy/releases/latest/download/Notchy.dmg)**
2. Open the downloaded file and drag **Notchy** onto the **Applications** folder
3. Open **Applications** and double-click **Notchy**. macOS will say it *"could not verify"* the app; click **Done**
   (this happens because the app isn't sold through Apple, not because anything is wrong)
4. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *"Notchy was blocked"*.
   Confirm with your password or Touch ID
5. In the welcome window, pick your tabs, click **Next: Permissions**, then **Allow All**. macOS asks for everything
   your tabs need in one go (calendar, microphone and speech recognition for voice, automation for music and Dark Mode,
   Accessibility for the talk key), so no feature stops to ask later. Updating from an older version? Notchy shows a
   *"finish setup"* pop-up once that opens the same page.

That's it. The island now lives in your notch. Hover over it to open it (no notch? push the cursor to the top center
of the screen). You only do step 4 once.

To quit or change settings, right-click the island or use the ⚙︎ in the expanded view.
Turn on **Launch at Login** there so it starts with your Mac.

## Build from source

Requires an Apple Silicon Mac with macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/rishidil/notchy.git
cd notchy
./build.sh install     # builds, copies to /Applications and launches
```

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
- **Models:** Claude Sonnet 5.5 by default for both Claude engines, with Opus 5.5 and Haiku 5.5 in Settings.
- **From Shortcuts or Raycast:** `notchy://ask?q=What%27s%20a%20good%20name%20for%20a%20cat` opens the AI tab with the
  question filled in. You press Return to send it (links can come from any website, so they never send by themselves).

### AI actions

Ask the AI to do things and it does them:

- **Timers & focus:** "set a timer for 12 minutes", "start a Pomodoro", "stop the timer"
- **To-dos:** "add call the bank to my list", "add pay rent, high priority", "check off the bank"
- **Calendar:** "put dentist on Friday at 3pm for an hour" (adds it to your default calendar)
- **Mac:** "turn on Dark Mode", "keep my Mac awake for 2 hours"
- **Look-ups:** "what's on my calendar tomorrow?", "what's left on my list?", "will it rain?", "brief me"

Every action shows up in the chat with **Undo**. By default the AI acts right away; switch on **Ask before acting** in
**Settings → Connections → AI actions, voice & daily brief** to get a **Confirm** button instead, or turn actions off
there. Actions always ask first when the request involves content from outside (files you dropped, web pages Claude
read, a `notchy://` link, or a reply from T3 Code), so a document or web page can't make the AI act on its own.

### Voice

Hold **Right ⌘** anywhere (or Right ⌥, set in Settings), say your question, and let go. The closed notch shows what you
said as you speak, and the answer arrives like any other. The AI tab also has a mic button. Speech is turned into text
by Apple's speech recognition, on your Mac for languages that support it (otherwise Apple's speech service, as with
dictation). Notchy only watches for that one key (never your typing). The microphone is on while you hold the key, or
after you click the mic or a Talk to AI Home button, until you click again or 60 seconds pass. It needs Microphone, Speech Recognition and Accessibility (for the hold-to-talk key);
**Settings → Permissions → Allow All** sets them up together with everything else.

### Daily brief

The first time you open the notch each morning (after 5am), the Home tab shows a short brief: today's meetings with a
**Join** button, the weather, open to-dos and timers, which T3 Code agents finished, failed or are waiting since last
night, and a count of the notifications you missed. Apple's on-device model writes the one-line summary, and Notchy drops it if it brings
up a meeting, agent, to-do, timer, notification, rain or snow that your brief doesn't have. Then, and without Apple
Intelligence, a plain one is used. Dismiss it with ✕, bring it back with **Brief me** in the AI tab, or turn it off in
Settings. It's put together entirely on your Mac.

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

Privacy: on-device answers never leave your Mac. With Claude, only what you type into the AI tab and the files you drop
on **Ask AI** are sent to Anthropic. Nothing else in Notchy (notifications, calendar, screen time, the shelf) is.

For how it all works under the hood, see the **[developer docs](https://rishidil.github.io/notchy/docs/)**.

## Connect T3 Code agents

Notchy can show your [T3 Code](https://t3.codes) agents in the notch.

1. **Install T3 Code** and open it once. That installs the `t3` command Notchy uses (`~/.local/bin/t3`).
   If it's missing, open T3 Code again, or run `t3 install` from T3 Code's terminal.
2. **Add your projects in T3 Code** as usual.
3. **Turn on the tab:** Notchy ⚙︎ → **Settings → Tabs** → switch on **Agents (T3 Code)**
   (or **Settings → Connections → T3 Code → Turn On Agents Tab**).
4. Check **Settings → Connections → T3 Code**: it should say *Connected* and list your projects. If a project is missing,
   click **Add Folder…** and choose its folder.

What you get:

- **Agents tab:** every thread across your projects, sorted by *Waiting for you*, *Working*, *Done*
  (not yet reviewed), then the rest. Click one to see its latest replies and send a message; a busy agent gets it as its
  next turn. **+ New** starts an agent in any project. **Open in T3** jumps to the project in the desktop app.
- **Approve and answer in the notch:** when an agent asks to run a command or change files, its request appears with
  **Approve**, **Approve for Session** and **Decline**. When it asks you a question, pick an option (or type your own
  answer) and it carries on.
- **Live activity:** while agents run, a small green dot sits beside the notch (with a count if several are working),
  so the notch doesn't drop down. When an agent needs you, the notch drops down for a moment (*"T3 has a question for
  you · Migrate the users table"*), then the dot turns orange. Click it to open that thread with its request ready to
  answer. Prefer the full line under the notch (*"Fix the login bug · Working · 3m"*)? Turn off
  **Settings → Features → Keep agents small while they work**.
- **Pop-ups** when an agent finishes, needs an approval or has a question. Click one to open that thread.

Good to know:

- **How approvals work.** The first time you approve or answer from the notch, Notchy asks T3 Code for its own access
  token (`t3 auth session issue`, limited to reading and operating threads). It's kept in your keychain and sent only to
  the T3 Code server on your Mac. Revoke it any time in **Settings → Connections → T3 Code → Disconnect**.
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
- **Google sign-in is locked down.** It uses the browser, PKCE and a one-time listener on your Mac only; the sign-in is
  kept in the keychain. To-dos that came from Google count as outside content, so after the AI reads them its actions
  need your confirmation.
- **Updates are verified.** An update is installed only if it's signed with the same certificate as the running app.

Found a security problem? Please open an issue on GitHub.

## Performance

Notchy is built to stay out of the way: about 1–3% CPU with music playing on an M-series Mac.

- It checks the pointer position on a light timer instead of reacting to every mouse event (high-rate mice send up to
  1,000 a second), and pauses background work while the display is asleep or the Mac is locked.
- It measures its own CPU every 30 seconds. If it ever averages over 10%, or the Mac is in Low Power Mode, it switches to
  **efficiency mode** and halves all background work. Control it in **Settings → About → Performance**.
- Seeing high CPU? Right-click the island → **Copy Diagnostics** and paste it into an issue. The report lists your Mac model,
  displays, which features are on and the CPU history, with no names, titles or personal data.

## Updates

From version 1.3, Notchy updates itself. It checks GitHub once a day (turn this off in **Settings → About**), shows
*"Notchy 1.x is available"* in the notch, and updates in a few seconds when you click it, keeping your settings and
permissions. Before installing, it verifies the download is signed with the same certificate as the app you're running.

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
Full Disk Access is the one you switch on yourself in System Settings.

| Feature | Permission | How |
| --- | --- | --- |
| AI (on-device) | Apple Intelligence turned on (macOS 26+) | System Settings → Apple Intelligence & Siri |
| AI (Claude) | Claude Code or T3 Code signed in to Claude, or an Anthropic API key | Settings → Connections → AI |
| Voice | Microphone, Speech Recognition, and Accessibility for the hold-to-talk key | Settings → Permissions → Allow All |
| AI calendar events | Calendars (the same access the Calendar tab uses) | Prompted on first launch |
| Calendar | Calendars | Prompted on first launch |
| Weather | Location (or **Settings → Features → Weather → Location → Choose a city**) | Prompted when the Weather tab is on |
| Bluetooth tab | Bluetooth | Prompted when the Bluetooth tab is on |
| Music controls, Dark Mode, Amphetamine | Automation (Spotify / Music / System Events / Amphetamine) | Prompted on first use |
| Notification previews & history | **Full Disk Access** | ⚙︎ → *Enable Notification Previews…*, then add **Notchy** with `+` |
| Replace system volume/brightness HUD | **Accessibility** | ⚙︎ → *Replace System Volume & Brightness HUD*, then allow it |
| Low Power Mode (from the battery reminder) | Your Mac password, asked each time you click the reminder to turn Low Power Mode on (not when it's already on). Not a permission, so it isn't in Allow All | Click the reminder; if you cancel, Notchy opens System Settings → Battery |

### Connect Google Calendar

Notchy reads calendars through macOS, so Google sync (including recurring events and Meet links) works by adding
your Google account to the Mac:

1. ⚙︎ → **Add Google / Other Calendar Account…** (or System Settings → Internet Accounts → Add Account → Google)
2. Sign in and make sure **Calendars** is turned on
3. Choose which calendars appear from the Calendar tab → **Calendars** menu

In the Calendar tab, the arrows move a day, week or month at a time, **Today** brings you back, and **Day / Week / Month**
switches the view (Notchy remembers your choice). In Week and Month, click a day to open it.

Tip: in Calendar.app → Settings → Accounts, set *Refresh Calendars* to **Push** or **Every 5 minutes** for faster updates.

### Sync to-dos with Google Tasks

If your copy of Notchy has Google Tasks turned on (the release builds do once the maintainer has set up the Google
client; building from source needs your own, see [CONTRIBUTING](CONTRIBUTING.md#google-tasks-optional)), connect it in
**Settings → Connections → Google Tasks**:

1. Click **Connect…**. Your browser opens Google's sign-in page; choose your account and allow access to your tasks.
2. Pick which Google list to sync with (the first one, "My Tasks", is chosen for you).

After that, your To-Do tab and that list stay the same on both sides: new to-dos, finished ones, due dates, notes and
deletions all travel both ways. If you change the same to-do in both places, the later change wins. The first time,
to-dos that already exist in both places with the same name are matched up, not duplicated. **Priorities stay on
your Mac.** It syncs when you open the To-Do tab, a few seconds after you change something, after your Mac wakes and
every 15 minutes. If Google can't be reached, Notchy tells you and tries again by itself.

- **What goes to Google:** the title, done state, due date and notes of your to-dos, to your own Google account. Nothing
  else about you or your Mac, and nothing from other tabs.
- **What Notchy can see:** only your Google Tasks (not Gmail, Drive or anything else in the account).
- **Where your sign-in lives:** in your Mac's keychain, never in a file.
- **To stop:** **Settings → Connections → Google Tasks → Disconnect.** It deletes the sign-in from your keychain right
  away and asks Google to forget Notchy. That request needs the internet: if your Mac is offline, remove Notchy yourself
  at [myaccount.google.com/permissions](https://myaccount.google.com/permissions). Your to-dos stay on your Mac and in
  Google Tasks, they just stop following each other.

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
| `ExpandedViews.swift` | Expanded tabs: Home, Timer, Shelf |
| `CalendarViews.swift`, `CalendarRange.swift`, `CalendarNavigation.swift` | Calendar tab: Day / Week / Month views, date math, loading and caching the visible range |
| `HomeShortcut.swift` | The Home tab's shortcut button and the actions it can run |
| `MusicController.swift` | Spotify / Apple Music via distributed notifications + AppleScript |
| `HUDServices.swift` | Volume (CoreAudio), brightness (DisplayServices), media-key event tap |
| `NotificationWatcher.swift` | Reads new entries from Notification Center's local database (read-only) |
| `SystemServices.swift` | Battery (IOKit), Calendar (EventKit), quick toggles, app shelf |
| `BatteryReminders.swift` | Low-battery reminder rules (pure, tested) and turning on Low Power Mode |
| `TimerService.swift`, `FileShelf.swift` | Timer/Pomodoro, file shelf and drop-action helpers |
| `FeatureTabs.swift` | Weather, To-Do, Lyrics, Bluetooth, System, Screen Time, Notifications tabs and drop actions |
| `SportsModels.swift`, `SportsService.swift`, `SportsTab.swift` | Live scores: ESPN parsing and scheduling (pure, tested), the service that fetches only when a followed game matters, the tab and the team picker |
| `WeatherService.swift`, `LyricsService.swift`, `BluetoothService.swift`, `SystemMonitor.swift`, `ScreenTimeTracker.swift`, `TodoStore.swift` | The services behind those tabs |
| `SettingsView.swift` | Settings / first-launch window |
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
| `DeveloperMode.swift`, `DeveloperView.swift` | Settings → Developer: members password check, Versions, Leave |
| `Efficiency.swift` | Low-power timers, CPU self-monitoring / efficiency mode, anonymous diagnostics |
| `DemoData.swift` | Sample data for screenshots (`--demo`; nothing saved) |
| `website/` | The Next.js + shadcn/ui website (deployed to GitHub Pages) |

Automation: `notchy://ask?q=…`, `notchy://open?tab=claude`, `notchy://timer?minutes=10`, `notchy://pomodoro`,
`notchy://settings` (handy for Shortcuts or Raycast).

### Tests

```bash
./scripts/test.sh                                              # unit tests (offline, ~1s)
NOTCHY_LIVE_ONDEVICE=1 ./scripts/test.sh                       # + Apple's on-device model
NOTCHY_LIVE_T3_CHAT=1 ./scripts/test.sh                        # + a real chat through T3 Code (your Claude plan)
NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh   # + real Claude API calls (a few cents)
NOTCHY_LIVE_T3=1 ./scripts/test.sh                             # + a round trip to the running T3 Code server
NOTCHY_LIVE_CLAUDE_CLI=1 ./scripts/test.sh                     # + your real `claude` app (a few tokens of your plan)
```

The suite covers request building, the streaming parser (text, thinking, web search, citations, paused turns,
refusals and fallbacks), attachments, credentials, engine routing, the on-device prompt, the API conversation against
a mocked server, the Claude Code engine against a fake `claude` command, the T3 Code chat engine end to end against a fake `t3` command and database, and T3 Code's
request/response format. More in the [developer docs](https://rishidil.github.io/notchy/docs/).

### Limitations

- **Music:** only Spotify and Apple Music. macOS 15.4+ blocks third-party apps from the system-wide Now Playing API,
  so browser audio (YouTube etc.) can't be shown.
- **Private APIs:** brightness and notification previews use private macOS APIs, which could break in a future macOS update.
- **Macs without a notch** (M1 Air, 13" Pro, iMac, external displays): the island stays invisible until something
  happens (music, a timer, volume…), then appears as a slim pill in the menu bar. Push the cursor to the top center of
  the screen to open it. Prefer a target to click? Turn on **Always show a small Notchy logo** in Settings → Features
  (or right-click the island → *Always Show Small Logo*) for a tiny logo at the top center. Turn off *Show Music & Timer
  in Menu Bar* to show only pop-ups.
- **Screen Time** is tallied by Notchy itself from the moment you turn the tab on (macOS has no public Screen Time API).
- **AI:** the on-device model needs macOS 26 with Apple Intelligence, and it's small (about 4,000 tokens of context, no
  web search). Claude Code answers questions only (no files or web). Claude via T3 Code needs T3 Code running; its chats are saved as T3 Code threads. On-device and API
  chats are kept for the current chat only (nothing is saved after you quit).
- **Privacy:** notification content, screen time and your files never leave your Mac, except what you choose to send
  to Claude. Weather requests send only
  approximate coordinates to Open-Meteo; lyrics lookups send the song title and artist to LRCLIB. If you connect
  Google Tasks, your to-dos' titles, done state, due dates and notes are synced with your own Google account
  (nothing else, and never priorities); Disconnect removes it.
- **Sports** asks ESPN's public scoreboard (`site.api.espn.com`) for the leagues of the teams you follow, and nothing else
  (no account, and nothing about you is sent). Notchy asks only for the schedule every few hours, once at each start
  time, and every 45 seconds or so while a team you follow is playing; it stops when the game ends and while your Mac
  sleeps. With no teams followed it never checks scores; opening **Settings → Features → Sports → Choose Teams…**
  downloads that league's team list, once. Pick teams in **Settings → Features → Sports**; the Sports tab turns
  on when you follow your first team.
