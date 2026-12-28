# Changelog

## 1.34.57: The switches row is easier to move

- **Fixed: the handle that moves the switches row in Settings → Home was tiny and hard to grab.** It now responds
  anywhere in a 28 × 28 pt area around it; it looks the same.

## 1.34.56: A far-away city's hours match its days

- **Fixed: a city in another time zone showed hours on your Mac's clock** under days named on the city's. The Weather
  tab, the Home weather tile and "Rain at …" now show the hours as the clock reads in that city.

## 1.34.55: The Calendar's week heading fits

- **Fixed: in the Calendar tab's Week view, a week across New Year was cut off as "Dec 27, 2026 – Ja…".** The
  heading now shows just the days ("Dec 27 – Jan 2") with the years on the line below ("2026 – 2027"), and fits in
  every language.

## 1.34.54: Every answer to an agent's question shows whole

- **Fixed: in the Agents tab, when an agent asked a question with several long answers, the answer buttons were cut
  off, sometimes to half a button or a thin sliver.** The answers now wrap onto more lines when there's room, and
  otherwise sit in one row you scroll sideways, so every button is whole and can be clicked, at every notch size.
  "Review in T3 Code" moved up next to the question's heading to make room.

## 1.34.53: Tests never touch the saved shelf

- **Behind the scenes: Notchy's own tests no longer save files to the shelf's settings.** Nothing changes in the app:
  your shelf is saved and restored exactly as before. This only keeps test runs from sharing (and leaving behind)
  shelf files.

## 1.34.52: Voice on a Mac with no microphone

- **Fixed: on a Mac with no microphone (such as a Mac mini with nothing plugged in), holding the talk key or clicking
  the mic asked for microphone access and then did nothing.** The mic button now hides, the AI tab says "Connect a
  microphone to talk", the talk key shows "No microphone" instead of listening, and Notchy no longer asks for
  microphone access you can't use. Plug in a microphone, a headset or AirPods and voice comes back on its own.

## 1.34.51: A locked Mac stays paused

- **Fixed: when the screen lit up on a locked Mac (you moved the mouse, or a notification arrived), Notchy started its
  background work again and Screen Time counted the time on the lock screen.** Both now wait until you unlock.

## 1.34.50: Update errors say what really went wrong

- **Fixed: when checking for or downloading an update failed, Notchy always said "You're offline", even when your Mac
  was online.** It now tells apart being offline, GitHub not answering, GitHub asking Notchy to wait (with how long),
  and a download that broke off, and says what to do next for each.

## 1.34.49: Update errors in plain words

- **Fixed: with Notchy opened straight from Downloads or from its disk image, Update Now showed a long file path
  like "Can't write to /private/var/folders/…".** It now says what to do in plain words: drag Notchy
  into Applications in Finder, then open it from there and try again. On an account that can't change Applications,
  it says to ask an administrator.

## 1.34.48: Tests for Reset Screen Time History

- **For contributors:** Reset Screen Time History now has tests. Tests always use a Screen Time file of their own,
  even ones that forget to ask for it, so running them never touches your Screen Time history. Nothing changes in the
  app itself.

## 1.34.47: Choose a city when Notchy can't find you

- **Fixed: when your Mac couldn't work out where it is (a Mac mini, no Wi-Fi nearby, Location turned off), the Weather
  tab only said "Couldn't find your location" with Try again, and there was no quick way to pick a city.** The tab
  now asks "Where are you?" and its **Choose a city** button opens a city search straight away. Pick a city and the
  forecast loads. To go back to your location, choose **Automatic** in **Settings → Features → Weather**.

## 1.34.46: Efficiency mode waits for a full busy minute after sleep

- **Fixed: Efficiency mode could switch on right after your Mac woke up.** A busy moment just before the display went
  to sleep and another just after it woke counted as one busy minute. Now only time awake counts, both for switching
  on and for switching off again.

## 1.34.45: Update links ask before installing

- **Fixed: a link could make Notchy install an update and restart without asking.** `notchy://update` links now only
  check for an update and open **Settings → About**, where you choose whether to install it.
## 1.34.44: Weather starts in your Mac's temperature unit

- **Fixed: the weather started in °F on a US Mac set to Celsius** in System Settings → General → Language & Region →
  Temperature (and in °C on a Mac set to Fahrenheit outside the US). Until you pick a unit in Settings → Features →
  Weather → Units, Notchy now uses your Mac's Temperature setting.

## 1.34.43: An impossible temperature can't crash Notchy

- **Fixed: a forecast with an impossible temperature in it could crash Notchy** when it showed the weather, answered a
  weather question or made your daily brief. A forecast with an odd number where a whole one belongs (like a 55.5%
  chance of rain) said "Weather unavailable". Now Notchy skips just the hour or day with the bad value and shows the
  rest of the forecast.

## 1.34.42: Weather tile hours fit narrow tiles

- **Fixed: on a narrow Home, the Weather tile's next hours could wrap onto two lines and spill out of the tile.** It
  now shows as many hours as fit.

## 1.34.41: Weather switches between °C and °F at once

- **Fixed: switching Settings → Features → Weather → Units kept showing the old numbers in the new unit** (3 °C showed
  as 3°F) until the next forecast arrived, or for good while you were offline. The forecast now switches the moment
  you pick a unit.

## 1.34.40: Clearer AI and voice messages

- **Voice and on-device AI messages now say what to do next.** On a Mac without a microphone, when speech recognition
  isn't available, or when Apple's model can't answer (a language it doesn't support yet, still getting ready, or
  busy), Notchy says what happened and what to try, such as asking Claude instead.
## 1.34.39: Out of the way of Apple's charging pill at once

- **Fixed: on a Mac with Apple's Dynamic Island, plugging in the charger during a timer or another live activity could
  draw Notchy under Apple's charging pill for about half a second.** Notchy now moves aside the moment you plug in or
  unplug, and does the same when AirPods or Beats headphones connect, the way it already did for volume and
  brightness.

## 1.34.38: Calendar invites can't make the AI act

- **Fixed: an event someone invited you to could steer the AI.** Anyone can put an event in your calendar, so once
  the AI has read your calendar or your daily brief in a chat, everything it wants to do in that chat waits for your
  **Confirm**. Start a **New Chat** to go back to your usual setting.
## 1.34.37: Agent buttons show their whole label

- **Fixed: in the Agents tab, "Open in T3 Code" broke onto two lines and hid the request's heading, and "Approve for
  this session" and "Review in T3 Code" were cut short.** The buttons keep one line and their whole label now:
  "Review in T3 Code" sits next to the heading, and the answers wrap onto a second line if the pane is too narrow.

## 1.34.36: The Music tab rests while music is paused

- **Fixed: the Music tab's progress bar kept redrawing every second while the music was paused.** It now moves only
  while music plays.

## 1.34.35: Drag an app anywhere in the apps list

- **Fixed: in Settings → Home, you couldn't drag an app to the end of the apps list.** A dragged app now takes the
  place of the app you drop it on, the same way tiles move.

## 1.34.34: Timer links can't crash Notchy

- **Fixed: a `notchy://timer` link with a nonsense length could crash Notchy.** Any website can open these links.
  Lengths that aren't a real number of minutes are now ignored, and timers top out at 24 hours.

## 1.34.33: Allow All names both settings you switch on

- **Fixed: Settings → Permissions said Full Disk Access was the only permission you turn on yourself.** Accessibility
  (for the volume and brightness pop-up and hold-to-talk) has to be switched on in System Settings too. The note now
  names both.

## 1.34.32: Clearer words everywhere

- **Every error now says what to do next.** Messages about Claude, T3 Code, updates, voice and Google Tasks tell you
  the next step (like "Open T3 Code, then try again") instead of only what went wrong, and no longer show codes.
- **Buttons, menus and settings use plain sentence case.** For example **Allow all**, **New chat** and **Launch at
  login**, and the right-click menu now uses the same names as Settings.
- **Settings paths are exact.** Hints point to the right page, like **Settings → Features → Weather**.

## 1.34.31: Same-name devices both show their battery

- **Fixed: two Bluetooth devices with the same name, like two pairs of AirPods, could show as one on the Battery
  tile.** Each device now shows its own battery.

## 1.34.30: The Weather tile never repeats an hour

- **Fixed: the night the clocks go back, the Weather tile could show the same hour twice.** Each hour is now its own.

## 1.34.29: Pomodoro lengths match everywhere

- **Fixed: the Timer tab let you set Pomodoro lengths that Settings doesn't allow, like a 1-minute focus.** Both now
  use the same limits: focus 5–120 minutes, short break 1–30, long break 5–60.

## 1.34.28: The Bluetooth tab on managed Macs

- **Fixed: on a Mac where a school, company or Screen Time blocks Bluetooth, the Bluetooth tab said Bluetooth was off.** It
  now says Bluetooth is managed for this Mac and who to ask.

## 1.34.27: Launch at login says what to do

- **Fixed: turning on Launch at login could switch itself straight back off.** If Notchy is off in System Settings
  → General → Login Items (or your Mac's settings need your OK), Notchy now opens Login Items and tells you to turn it
  on there.

## 1.34.26: Drop files on the Dynamic Island from Finder

- **Fixed: dragging a file from Finder to the Dynamic Island could leave Notchy closed.** Drag one or more files toward
  the camera and the drop choices open. Keep holding until **Keep on Shelf**, **AirDrop** or another choice lights up,
  then let go. Thanks to Hanson Wen (@Hilo-Hilo) for the fix.

## 1.34.25: Settings → Permissions turns green

- **Fixed: Settings → Permissions → Automation stayed on Allow unless Music and Spotify were open.** macOS can only
  answer for apps that are open, so the row never turned green. Apps that aren't open no longer hold it back: Music
  and Spotify are asked when you open them.
- **Fixed: Allow all skipped the calendar when Notchy could only add events.** It now asks for full access, as the
  Calendar row's Allow button does, so your meetings can show.

## 1.34.24: Notification previews work on macOS Sonoma

- **Fixed: on macOS 14 Sonoma, notification previews and the Notifications tab never worked.** Settings kept asking
  for Full Disk Access even after you turned it on. Notchy now reads notifications on every supported macOS.

## 1.34.23: Updates always run on your Mac

- **Fixed: a future update could need a newer macOS than your Mac has, and Notchy would still install it.** It then
  wouldn't open, and the version that worked was gone. Notchy now offers only versions your macOS can run. When a
  newer one needs a newer macOS, Settings → About says so and keeps your current version.

## 1.34.22: The demo's buttons stay in the demo

- **Fixed: buttons in Notchy's demo could act on your Mac.** Play could control your real Spotify, a question could
  go to a real AI (which can add calendar events or start T3 Code chats), and Check now, Launch at login, Allow all,
  the microphone, Bluetooth, Join and file drops all did the real thing. In the demo they now change only sample
  data, and the Permissions page shows sample permissions instead of your Mac's.

## 1.34.21: A paused timer rests

- **Fixed: a paused timer kept redrawing the Timer tab four times a second, and the notch once a second.** Nothing
  moves while it's paused, so now nothing redraws until you resume it.

## 1.34.20: Far-away cities show the right days

- **Fixed: with a city far from your time zone picked for the weather, its days could be named a day off.** The
  forecast's days, and "Today", now follow that city's own calendar.

## 1.34.19: The forecast shows even when a value is missing

- **Fixed: the weather could say "Weather unavailable" when the forecast was missing one value, like the wind.** Now
  Notchy shows everything the forecast has and leaves out only what's missing.

## 1.34.18: Screen Time no longer redraws the notch

- **Fixed: with the Screen Time tab on, the notch redrew itself every 30 seconds while you used your Mac.** The closed
  notch never shows Screen Time, and the tab now updates only when the minutes it shows change.

## 1.34.17: A check for what macOS does on its own

- **For contributors: `./scripts/motion-check.sh --events`** plays what macOS and Apple's Dynamic Island do by
  themselves (plugging the charger in and out, the volume key, a notification, a desktop switch) and checks every
  frame, including that Notchy never draws under Apple's island. It uses demo mode only and never reads your battery
  or keys. Nothing changes in the app itself.

## 1.34.16: The demo never touches your settings

- **Fixed: Notchy's demo read your settings and could change them.** It started from your notch size, tabs and
  saved shelf, and clicking a switch, muting an app or dropping a file in the demo saved it into your real settings.
  The demo now has settings of its own that start fresh every time, so it shows only sample data and leaves yours
  alone.

## 1.34.15: The demo shows sample apps everywhere

- **Fixed: Notchy's demo showed apps from the Mac it ran on.** The app shelf, notification icons and Settings → Home
  in the demo (and the website's clips made from it) showed that Mac's own shelf and installed apps. The demo now
  shows the same sample apps and icons on every Mac, and never looks up, opens or adds a real app.

## 1.34.14: The weather follows your Mac

- **Fixed: after you took your Mac somewhere else, the weather stayed on the place where Notchy started.** Notchy now
  checks where your Mac is again every half hour, and uses the last place it knew if it can't tell.

## 1.34.13: An odd weather reply can't crash Notchy

- **Fixed: an incomplete forecast from the weather service could make Notchy quit.** A gap in the forecast also hid
  the whole forecast. Now Notchy shows the hours and days it has, and skips the rest.

## 1.34.12: Timers finish on time after your Mac sleeps

- **Fixed: a timer that ended while your Mac was asleep stayed at 0:00 after it woke.** It then finished minutes late.
  Now it finishes as soon as the Mac wakes, and a Pomodoro moves on to its next phase.

## 1.34.11: "Meeting soon" shows even during a longer event

- **Fixed: the notch didn't count down to a meeting while another event was still going.** A long event already under
  way, like a focus block or a timed "Out of office", hid the meeting starting in a few minutes. Now the countdown is
  always for the next event to start.

## 1.34.10: Google Tasks never merges two different to-dos

- **Fixed: the first Google Tasks sync could merge two unrelated to-dos that had the same name.** One of them could
  lose its notes, due date or done state. Now a to-do and a Google task are only matched when everything about them is
  the same. Otherwise both are kept. After you disconnect and connect again, each to-do goes back to its own task, so
  what you finished in the meantime, here or on your phone, stays finished.

## 1.34.9: Apple Music shows the right cover after a fast skip

- **Fixed: skipping quickly in Apple Music could show the previous song's cover on the new one.** Notchy now checks
  that the cover it read belongs to the song on screen, and reads it again if Music had already moved on.

## 1.34.8: The week view opens on today in every window

- **Fixed: the week view could still open at the start of the week in Notchy's demo screenshots.** The list now moves
  itself to today as well, so it lands there even in a window nothing has drawn yet.

## 1.34.7: The AI tab opens at your latest question

- **Fixed: a long answer opened scrolled to its end, hiding your question.** The AI tab now opens with your latest
  question and its files at the top, so you read the answer from the start. While an answer is still coming in, it
  keeps following the end.

## 1.34.6: The week view always opens on today

- **Fixed: the Calendar's week view could open at Monday with the last day cut off.** If the week appeared while the
  notch was still opening, it didn't scroll to today. It now settles on today every time.

## 1.34.5: The Screen Time demo shows sample apps

- **Fixed: demo mode's Screen Time tab showed an app from your Mac.** The sample used a real app's ID, so its name and
  icon came from whatever was installed (one Mac showed "Grok Build"). The demo now lists sample apps with fixed names
  and icons on every Mac.

## 1.34.4: Album art always matches the song

- **Fixed: the previous song's album art could show on the next one.** When Spotify moved to a song without artwork
  while the last cover was still loading, that old cover appeared on the new song. Now a late cover is dropped.

## 1.34.3: Demo mode's switches leave your Mac alone

- **Fixed: in demo mode, the Dark Mode and Keep Awake switches showed and changed your real Mac.** Demo mode now shows
  sample switches, and flipping them changes only the demo, never your Mac's appearance or sleep settings. The Sleep
  display and Screenshot buttons do nothing in demo mode either.

## 1.34.2: The System tab redraws once a second

- **Fixed: with the System tab open, Notchy redrew the island about ten times a second.** Each new reading of your
  CPU, memory, network and disk redrew it separately. It now redraws once a second at most, and only when a reading
  changed. Nothing about what you see changes.

## 1.34.1: Music no longer redraws the notch for nothing

- **Fixed: while music played, Notchy redrew the island several extra times on every check.** Every 20 seconds, and
  each time Spotify or Music reported in, it redrew the island even when the song, artist and position hadn't changed.
  It now redraws only when something you'd see changes. Nothing about what you see changes.

## 1.34.0: Groundwork for syncing your to-dos

- **Nothing changes yet.** This prepares the To-Do tab to sync with an online task list later. It stays switched
  off in this version, so your to-dos stay on your Mac.
- **Clearer privacy note in Settings → Connections → AI.** When Claude answers, what it looks up on your Mac to answer
  (like your to-dos or calendar) is sent to Anthropic too, and the note now says so. The FAQ on the website says the
  same.

## 1.33.0: Groundwork for mail in your morning brief

- **Nothing changes yet.** This prepares Notchy to add mail to the morning brief later. Notchy's summary of your
  mail is written by Apple Intelligence on your Mac and is never sent to Claude, even if you picked Claude for
  questions. Without Apple Intelligence you'd see who wrote and the subject instead. Links in mail are never opened,
  and mail can't make Notchy do anything.

## 1.32.7: The island's edge is no longer cut off when it reopens quickly

- **On a Mac with a Dynamic Island, closing the island and opening it again right away no longer clips its edge.**
  If it reopened taller within about half a second, its bounce could poke a few points outside its window for a
  moment.

## 1.32.6: Touchscreen: the island stays open after a tap, closes after a few seconds or when you swipe up

- **The island stays open after you tap it with a finger.** On a touchscreen Mac it could vanish as soon as you
  lifted your finger. Now it stays open while you use it and closes by itself a few seconds after your last touch,
  or right away when you tap somewhere else.
- **Swiping up with a finger closes it.** On some touchscreen Macs, swiping up on the open island did nothing,
  because macOS reports a finger drag there in a different way. Notchy now sees it. Taps, buttons and dragging a
  list work as before.

## 1.32.5: Demo mode shows only sample data

- **Fixed: demo mode showed your Mac's real battery, volume and brightness.** The battery level on the website's clips
  changed from one frame to the next. Demo mode now shows the same sample readings every time, never takes your
  volume and brightness keys, and never changes your real volume or brightness when you move a slider.

## 1.32.4: No idle redraws without calendar access

- **Fixed: without calendar access, Notchy redrew the island every 30 seconds for nothing.** This happened if you said no
  to calendar access or hadn't answered yet. It now checks quietly and changes the island only when your calendar
  does. Nothing about what you see changes.

## 1.32.3: Agents stop redrawing the notch while nothing happens

- **Fixed: with the Agents tab on, Notchy redrew the whole island every few seconds while your agents sat idle.** If
  T3 Code isn't installed, this happened on every check. Each check now changes the island only when something about
  your agents actually changed, so Notchy stays idle. Nothing about what you see changes.

## 1.32.2: No more double charging pop-up

- **Fixed: plugging in showed two charging pop-ups on Macs with Apple's Dynamic Island.** Apple's island shows its own
  charging pill, and Notchy's pop-up sat underneath it, blurred and cut off. Apple's island now shows charging on its
  own. Low battery reminders at 20% and 10% still come from Notchy, and Macs without Apple's island keep Notchy's
  charging pop-up.

## 1.32.1: Settings → Home no longer freezes Notchy

- **Fixed: opening Settings → Home could freeze Notchy.** The page kept redrawing itself in a loop. Notchy used all of one
  processor core, and clicks, menus and the island stopped responding until you quit it. This happened most while
  something else in Notchy was updating, like an agent at work or music playing. The page now redraws only when your
  layout or apps actually change.

## 1.32.0: Connect Outlook calendars

- **Microsoft Outlook sits next to Google.** **Settings → Connections → Calendar accounts** now has a Microsoft
  Outlook row: **Connect Microsoft…** opens your Mac's Internet Accounts, where you choose Microsoft Exchange and sign in
  with your Outlook, work or school email, and the row shows Connected once its calendars appear. Work or school accounts may need your
  IT team to allow the Mac Calendar app. There's no new sign-in or permission: Notchy reads them through macOS, as it
  does Google.
- **The Calendar tab no longer only suggests Google.** It shows **+ Add account** until you have a Google or
  Microsoft calendar, and its menu reads **Add Google, Outlook or Other Account…**.

## 1.31.0: Home tiles that fit what you need

- **Every tile comes in the sizes that make sense.** Most tiles now have Small, Medium, Large and Wide versions, and
  each size shows a little more: a Small weather tile is the temperature with today's high and low, Medium adds the
  next 4 hours, Large adds the next 3 days, Wide shows 6 hours with the chance of rain. In **Settings → Home**, each
  size is named and says what it adds.
- **Small tiles are one click.** A Small tile does its obvious thing when you click it: play or pause, start your last
  timer, flip its switch, or open its tab.
- **No more empty cards.** Next event is now called Calendar. On a free day it leaves Home (a Small calendar shows
  today's date instead), or, if you keep it, says you're free and what's first tomorrow. Without calendar access it
  offers **Allow Calendar**. An idle timer offers one-click starts (5, 15 or 25 minutes, and more when it's Wide), and
  To-dos says "All done" with a button to add one.
- **A new standard Home.** With a Dynamic Island: Calendar, weather and the timer, then the switches beside Ask AI,
  the sliders and your apps. With a notch, now playing joins them on the left. Layouts you saved keep working; a tile
  saved at a size it no longer has takes the nearest one, in every layout you keep. Weather is in it only while the
  Weather tab is on, so nothing asks for your location unless you turned weather on or added the tile. A tile you add
  starts at the size its job needs (Medium for now playing, Calendar and To-dos).
- **The preview in Settings → Home matches your notch, size for size.** A Medium calendar on a free day is listed as
  hidden ("No more events today") while a Small one stays. A hidden battery tile says why: no battery here and the
  Bluetooth tab off, or no connected device reporting one.
- **Tiles keep up and are easy to hit.** Calendar counts down to your next event and shows Join 10 minutes before it
  starts. A Large to-do tile shows two to-dos and Add a to-do, each a full row tall, so a click always checks off the
  one you meant. A Tall agents tile shows three agents; click a row to review that agent in the Agents tab. The battery tile
  says "Plugged in" when your Mac is full on power, and names your AirPods instead of calling them "On battery".

## 1.30.0: Labelled switches and bigger sliders on Home

- **Home's switches say what they do.** Keep Awake, Mute and Dark Mode are now labelled switches instead of plain
  circles, and a filled disc means the switch is on. Screenshot and Sleep Display are actions, so they never look
  "on". A switches tile holds as many as its size fits: Medium 3, Wide all five (Keep Awake, Mute and Dark Mode come
  first). In **Settings → Home**, click the switches row to pick which ones; the list says how many its size holds.
  A Medium row you saved with more than three shows your first three; the rest are kept, so making it Wide brings
  them back in your order. Making a single switch tile bigger keeps its switch first.
  Right-click Keep Awake for its durations, as before.
- **Keep Awake shows the time left.** Pick a duration (right-click Keep Awake) and the switch counts down ("1 hr left";
  "Keep Awake 45m" on a Medium tile). Without Amphetamine, a duration now really ends on time; before, Notchy kept your
  Mac awake until you turned it off. That holds even if you install Amphetamine while a session runs.
- **Volume and brightness are easier to grab.** The sliders are now 28 pt tall bars that fill as you drag, with the
  level shown in Medium and Wide tiles. Click anywhere on one to jump there, or scroll up and down over it (Home doesn't scroll along, and a sideways
  swipe still switches tabs).
- **Even spacing.** Home's tiles now sit 8 pt apart in both directions, and every button on a tile is at least 28 pt
  to click. Home is a little taller than before. When the whole morning brief would push tiles out of view, it shows
  as one line, so every tile still fits; dismiss it to free the room. If Home ever has more tiles than fit, the
  bottom edge fades to show there's more to scroll.

## 1.29.0: Several Home layouts, switched by Focus

- **Keep more than one Home.** In **Settings → Home**, pick a layout at the top, or use **Layouts** to add a new one,
  duplicate, rename or delete it. You can keep up to 8, like "Everyday", "Work" and "School". The builder edits the
  layout you picked, and **Use on Home** shows it on your notch. Your current Home becomes "Everyday".
- **Switch from the notch.** With two or more layouts, Home shows the layout's name next to **Edit**. Click it to switch.
- **Let a Focus switch Home for you.** Open **System Settings → Focus**, pick a Focus, click **Add Filter**, choose
  **Notchy** and pick a layout. Home shows it while that Focus is on and goes back when it ends. If you pick a layout
  yourself in the meantime, yours stays.
- **Use it in Shortcuts.** The new **Set Notchy Home layout** action switches Home from any shortcut, or from a Focus
  automation in the Shortcuts app.
- **The apps tile is shared.** Every layout shows the same apps (the ones in **Settings → Connections → App shelf**),
  so changing them in one layout changes them everywhere. Switches and the other tiles are per layout.
- These can only switch between your own saved layouts. They can't add, change or delete one, and they need no new
  permissions.

## 1.28.0: Pick what's on your switches and apps tiles

- **Choose the switches in the switches row.** In **Settings → Home**, click the switches row to pick which of Dark
  Mode, Keep Awake, Mute, Screenshot and Sleep Display it holds, and their order.
- **Drop a switch on the row to put it in.** Dragging a single switch tile onto the switches row now adds that switch
  to the row instead of swapping the two tiles. Drag a switch out of the row onto Home to give it a tile of its own.
- **Each switch is in one place.** A switch on a tile of its own isn't also in the row. Picking it in the row's
  **Add Switch** menu moves it into the row, and layouts saved by 1.27 that showed a switch twice now show it once.
- **Choose the apps on the apps tile.** Click the apps tile to add apps, remove them or change their order (with the
  buttons, or by dragging them in the list). They're the same apps as **Settings → Connections → App shelf**. Home
  and the app shelf hold up to 40 apps; when you pick more than fit, Notchy says how many weren't added.
- **Move the switches row by its handle.** Dragging a switch in the row takes that switch out, so drag the small
  handle at the row's corner to move the whole row.
- **Nothing changes until you click Save**, as with the rest of Home. Layouts saved by 1.27 load as they were.

## 1.27.2: Home looks the way Settings → Home shows it

- **The preview in Settings → Home now matches your notch.** It lays tiles out the way Home shows them right now:
  tiles with nothing to show (like now playing with no music) step aside and the rest move up, just as on your notch.
  Before, the preview showed every tile, so after Save your notch could look different from what you'd built.
- **See which tiles are hidden, and why.** Hidden tiles are listed under the preview with the reason, like "Nothing is
  playing" or "No timer is set". Click one to change it, for example to keep it on Home even when it's empty.
- **Weather, agents and scores tiles fill in even with their tab off.** Adding one to Home now starts what it needs.
  Before, it stayed hidden for good, so Save seemed to do nothing. With the tab off, the tile updates while Home is
  open, so nothing runs in the background. A Weather tile also asks for Location (**Settings → Permissions → Allow
  All** includes it), and if Location is off it tells you how to fix it. **Settings → Permissions → Location** now
  says plainly that your rough location goes to Open-Meteo for the forecast, or pick a city instead.
- **A tile alone stays quiet.** An agents tile with the Agents tab off shows the count but plays no sound and shows no
  pop-ups, and nothing checks while your display sleeps. If you install T3 Code after adding the tile, it finds it.
- **Using a Medium or Small notch?** Settings → Home says Home shows tiles only on the Large notch and offers
  **Switch to Large**.

## 1.27.0: Build your own Home

- **Choose what Home shows in Settings → Home.** Drag tiles onto a true-size preview of your notch: now playing, next
  event, weather, timer, to-dos, agents, switches, volume, brightness, apps, Ask AI, battery and scores. Pick each
  tile's size (Small, Medium, Large, Wide or Tall) and drag tiles to change their order. The preview uses sample data.
- **Nothing changes until you click Save.** Revert throws away changes you haven't saved, and Reset to Default brings
  back the tiles Home came with. Not everyone can drag, so every tile can also be added with **Add** and moved with
  **Move Earlier** and **Move Later**. Unsaved changes wait for you while you visit other Settings pages or close
  Settings, until you quit Notchy.
- **See where Home scrolls.** When your tiles are taller than Home, the preview draws a line where Home starts to
  scroll.
- **Tiles hide when they have nothing to show**, like now playing with no music. Turn that off for any tile.
- **An Edit button on Home** opens the builder. It sits under your tiles, and steps aside while the morning brief
  shows.

## 1.26.1: A slow keychain no longer freezes the notch

- **The notch stays responsive while your Mac's keychain is slow.** Notchy checks your keychain to see whether a Claude
  API key or a T3 Code access token is saved. It used to do this on the thread that draws the notch, so a locked or
  busy keychain (for example while iCloud Keychain syncs) could freeze the island. Those checks now run in the
  background, and Settings fills in a moment later. Nothing else changes: your key and token stay in the keychain.

## 1.26.0: Home is now made of tiles

- **Home is now built from tiles**, ready for the Home builder coming next, where you'll pick which tiles Home shows
  and how big each one is. With a Dynamic Island, Home looks the same as before.
- **On a Mac with a notch, Home is laid out on the new grid.** Music and your next event sit side by side, with your
  apps under the event, then the switches and Ask AI, then volume and brightness. Home is a little taller than before.
- **Too many apps for the row?** The last spot shows "+N": click it to open the rest.

## 1.25.7: Claude via T3 Code answers no longer go missing

- **Slow replies from Claude via T3 Code now show up.** When T3 Code was busy, it could finish a chat a moment before
  saving Claude's reply, and Notchy showed "(No answer)" even though Claude had answered. Notchy now waits up to 10
  seconds for the reply. If it still doesn't come, Notchy tells you to open the chat in T3 Code to read it.

## 1.25.6: Set a to-do's priority without hovering

- **Every open to-do shows its flag.** Before, the priority flag only appeared when the pointer was over a to-do, so
  on a touchscreen you couldn't find it. Now a faint flag sits on every open to-do: tap or click it to go from no
  priority to Low, Medium and High. Right-click still works too.
- **Pick a priority as you add.** The "Add a to-do" field has its own flag. Tap it before pressing Return to add the
  to-do with that priority; it goes back to no priority for the next one.

## 1.25.5: Smoother tab switches in demo mode

- **Demo mode switches tabs the way a click does.** Its tab screens now ease to the new tab's height instead of
  jumping, so recordings and clips match what you see when you use Notchy.
- **The motion check no longer flags things that aren't wrong.** On a Mac with a notch it now knows the island's
  rounded shoulders and corners and the eased tab switch, so it stops reporting a narrower island or a jump on every
  tab change, and still catches a real one-frame jump.

## 1.25.4: Fewer checks on your agents once you close Notchy

- **Notchy stops checking on your agents as often once you close it.** If you closed the island while the Agents tab
  was showing, it kept checking T3 Code at the faster pace it uses while you watch, until you switched tabs. Now it
  slows down as soon as the island closes and speeds up again when you open the Agents tab, saving battery.

## 1.25.3: More checks so fixed bugs stay fixed

- **Behind the scenes: more automatic checks so fixed bugs stay fixed.** Nothing changes in how Notchy looks or works.

## 1.25.2: Close the island with a finger

- **Swipe up to close.** On a touchscreen Mac, swipe up on the open island to close it, like the Dynamic Island on
  iPhone. Start the swipe outside any list, since dragging a list scrolls it.
- **It closes by itself again.** After you open the island with a finger, it now closes a few seconds after you stop
  touching it, just like when the pointer moves away. Tapping somewhere else closes it right away. It stays open while
  you're typing in it, including a new to-do. Opened with the laptop button in the menu bar, it stays open until you
  tap the button again or tap somewhere else.
- Sideways finger drags still move sliders and rows inside a tab; tap a tab to switch.

## 1.25.1: Smoother tabs and volume handover

- **No more jump when you open the AI tab.** On a MacBook Pro with Apple's Dynamic Island, switching to a taller tab
  (like AI) made the whole open island drop down about 30 points and spring back up. It now stays put and simply
  grows. The same fix stops the island jittering while it slides down out of the way of Apple's volume and brightness
  indicator.
- **The first frame of every change is drawn whole.** The island's window now grows before the island draws, so the
  start of an animation is never cut off.
- **Less work when you open the AI tab.** Notchy still checks which AI is ready each time you open it, but now does the
  slow parts in the background and only redraws when something actually changed, so the tab's animation isn't
  interrupted.

## 1.25.0: Live activities that fit the Dynamic Island

- **One slim capsule, not a banner.** On a MacBook Pro with Apple's Dynamic Island, agents at work, the AI answering
  and live scores now sit right beside Apple's island in one black capsule, exactly as tall as Apple's own pill: an
  icon on the left, a dot, count or score on the right. No more second line hanging below the menu bar. This works
  at the Large and Medium notch sizes.
- **Still glanceable.** A green dot means agents are working, an orange hand and dot mean one needs you, and a
  number shows when there are several. A live score shows as "3–2". Hover or click to see the details.
- **Words stay where they matter.** Notifications, pop-ups like "Path copied", "Timer finished", what you're saying
  and the lyric you asked for still get a slim line of text.
- On a Dynamic Island Mac agents are always shown small, so **Settings → Features → Keep agents small while they work**
  now appears only on other Macs. Nothing changes on Macs without a Dynamic Island.

## 1.24.2: Less battery use while T3 Code works

- **Notchy uses less battery while T3 Code works.** A thread T3 Code doesn't list (such as a forked chat) made
  Notchy re-read all your agents every few seconds while T3 Code was busy. Notchy now checks once and moves on.

## 1.24.1: Liquid Glass that looks like glass

- **Real Liquid Glass.** With **Settings → Features → Notch → Look → Liquid Glass**, the open notch and pop-ups now
  look like Apple's glass: dark and clear, with a bright edge and your wallpaper bending at the rim. Before, they
  showed as flat, milky gray frost.
- **A softer top.** The black strip around the camera now melts into the glass instead of ending in a hard line.
- Text stays easy to read over light and dark wallpapers. Black is still the default and hasn't changed.

## 1.24.0: See every agent at work

- **Sub-agents show up.** When a T3 Code agent hands part of its work to a helper (a sub-agent), the helper now
  appears in the **Agents** tab under the same project, marked "sub-agent". Before, only the agent that started it
  showed, so work could be going on that Notchy didn't count.
- **Counted like any agent.** Helpers count toward "working", show the green dot while they run, and you can approve
  their requests or answer their questions right in the notch. You get a pop-up when one needs you, but not when
  one finishes: the agent that started it tells you when the whole job is done. To tell a helper something, reply
  to the agent that started it.
- Helpers you archived in T3 Code stay hidden.

## 1.23.1: Clicks always reach your apps

- **Nothing blocked in the middle of the screen.** On MacBook Pros with Apple's Dynamic Island, Notchy no longer
  blocks clicks and touches in the middle of the screen while it shows something like a timer or a working agent.
  Only the island responds (and, while it sits below a large Apple island, the space just above it).
- **Steady while you switch desktops.** Swiping between desktops or full-screen apps no longer makes the island slide,
  shrink or stretch. It stays put and adjusts once Apple's island has settled.
- **No blink when switching tabs.** Leaving the AI, Agents or To-Do tab no longer makes the open island flash away for
  a moment. Typing still goes straight back to the app you were using.
- **Out of the way of volume and brightness sooner.** When Apple's island shows the volume or brightness indicator,
  Notchy moves aside the moment the change happens, using the size Apple showed last time, so the indicator no longer
  overlaps it for the first frames.

## 1.23.0: Liquid Glass

- **A Liquid Glass look.** Choose **Settings → Features → Notch → Look → Liquid Glass** (macOS 26 or later). The open
  notch and pop-ups (and, on Macs without Apple's Dynamic Island, the volume and brightness display) then let your
  wallpaper show through.
- **Still one piece.** The strip around the camera stays black, so the notch keeps looking like part of your Mac.
  The closed notch is plain black too, so it costs nothing extra while it sits idle.
- **Black stays the default.** Nothing changes until you pick glass, and the notch stays black when **Reduce
  transparency** is on in System Settings → Accessibility → Display.

## 1.22.3: Volume and brightness hand over instantly

- **No more waiting for the notch to move.** On a MacBook Pro with Apple's Dynamic Island, Notchy now moves aside
  as Apple's island grows to show the volume or brightness, and slides back as soon as it's gone. Volume reacts
  right away, brightness as soon as macOS reports the change. This works whether Notchy is open or showing a live
  activity, and feels like one surface handing over.
- If you've already allowed Accessibility (for hold-to-talk), Notchy reacts to the volume and brightness keys
  themselves, even at full volume or brightness. It never asks for Accessibility just for this.
- Nothing extra runs between changes: Notchy only watches closely for a moment after each one, and now checks the
  screen brightness less often while nothing changes.
- On every Mac, Notchy's own brightness bar now appears as soon as the brightness changes, instead of up to half a
  second later.

## 1.22.2: Your menus and keyboard stay yours

- **Menus keep working.** The menu bar no longer stops responding while Notchy's Settings is open, or after you
  close it: the app you were using gets its menus back right away.
- **Typing goes where you expect.** When the island closes, or you leave a tab you were typing in, the keyboard goes
  straight back to the app you were using. Before, keystrokes could vanish into the hidden island.
- **Settings behaves like a normal window.** While it's open, Notchy shows in the Dock with its own menus, so copy,
  paste, select all and Command-W work. The Dock icon goes away when you close Settings.

## 1.22.1: Ready for the new MacBook Pro

- **No more freeze at launch.** Notchy no longer stops responding when it starts before you've answered macOS's
  Bluetooth question. The Bluetooth tab now has an **Allow Bluetooth** button, and you can also allow it in
  **Settings → Permissions**.
- **Easier to read.** Screen Time's weekdays, the timer's "min", song times and agents' questions are now never
  smaller than 9.5 points.
- **Checked on the 14-inch MacBook Pro with M5 Pro.** The notch's top row lines up with macOS 27's taller menu bar at
  every notch size and display scaling.

## 1.22.0: a smaller notch

- **Pick a notch size.** Open **Settings → Notch size** and choose **Large** (the notch you know), **Medium** or
  **Small**. Medium and Small aren't just scaled down: they're rebuilt to show only the essentials.
- **Medium** is slimmer. Live activities are an icon and a short number or word beside the notch, with one slim line
  underneath only where words matter (a notification, a pop-up, a score). The open panel is narrower and denser.
- **Small** is barely wider than the notch itself: just icons, dots and numbers, with a timer ring that empties as
  time runs out. Short text pop-ups (like "Path copied") and "Timer finished" get a slim line of text under the notch. The open panel is one small column with only the tabs you choose.
- **You decide what shows.** For Medium and Small, tick the live activities you want in the closed notch (timer,
  agents, AI, meeting, music, scores, notifications, battery, devices, volume, updates) and the tabs you want in the
  open panel. Small starts with your timer, agents that need you, the AI answering, meetings about to start and music; Medium adds a few more.
- Medium and Small follow Large for the AI tab: if AI is on at Large it's on at Medium and Small too, so hold-to-talk,
  `notchy://ask` and "Ask Claude" on a dropped file work out of the box. If you turned AI off at Large, it stays off
  at the other sizes until you turn it on there, so nothing starts listening that you switched off. A size follows
  Large until you change its own tabs; after that it keeps its own AI choice, so turn AI off there too. Ticking an
  activity whose tab is already there doesn't count as changing the tabs. With AI off, hold-to-talk stops listening (it says so in Settings) and a
  question that needs the AI tells you it's off, and the notice opens the settings for the size you're using. Turning
  AI off also drops a question an Ask link was holding for you.
- **Settings → Permissions** now asks for Bluetooth when **Devices connecting** is on at Medium or Small, even without
  the Bluetooth tab, and **Allow All** includes it. Those connection pop-ups need no background checking, so they cost
  nothing while nothing connects.
- Medium and Small also work on a MacBook with Apple's Dynamic Island, and follow the tab order you set in
  **Settings → Tabs**, which now tells you when Medium or Small is the one in use. Apple's island still keeps what it
  shows (music, volume and brightness, AirPods and Beats connecting), so Notchy never shows those twice, whatever
  the size, and music and volume have no switch on that Mac.
- Pop-ups about something you just did ("Path copied", "Compressing…") always show, and Notchy updates are their own
  switch, on by default. Live scores work at Small too.
- Switching size animates. Large looks and works as before; at any size, holding the talk key or opening an Ask link
  while the AI tab is off now shows a short notice. Changing the size never changes your Large tabs.
- **Agents: a click can't approve something you didn't see.** Approve, Deny and answer buttons wait a moment after a
  new request appears (or the panel opens), so a double-click can't land on the next request. A question that appears
  while you type is never answered by Return until you've seen it, a thread you start no longer pulls you away from
  one you're typing in, and links from other apps don't switch tabs while the panel is open. An Ask link's question
  waits for you meanwhile: it fills an empty AI tab when you open it yourself, or a pop-up offers it once the panel
  closes. It never overwrites what you've typed and is never sent for you. After you answer a request, the next Return
  sends your message, and a request that isn't waiting any more says so.
  A message or new thread that T3 Code may have received, but Notchy couldn't confirm (it timed out, say), comes back
  into the box with a note to check T3 Code first, and the next Return waits once so it isn't sent twice. A thread
  that fails to start after you've closed or reopened its box never puts the old text into the new one, and a link's
  "AI is off" notice never replaces a pop-up that's already showing.
  A message that fails to send while you're on another tab comes back into its box when you return, and holding the
  talk key with AI off waits instead of replacing a pop-up you can click (an agent that needs you, an update).
  Hovering the notch opens the agent the pop-up named, even if another one is waiting too.
- **Medium fits more Macs.** With a wide notch, Medium's tabs move to their own row instead of pushing the battery
  and gear off the panel, and Home's switches always fit. Small's notification setting now says it shows the app's
  icon. A paused timer no longer redraws the notch every second.

## 1.21.0: one island, never twice

On a MacBook Pro with Apple's Dynamic Island, Notchy now works with it instead of beside it, and doesn't show the
same thing twice.

- **Apple's island keeps what macOS shows there.** Music, volume and brightness, and AirPods or Beats headphones
  connecting appear only in Apple's island. Notchy hides its connection pop-up for headphones it identifies as
  AirPods or Beats, even if you renamed them. Other headphones keep Notchy's pop-up.
  Notchy still adds the current lyric under the island if you turned lyrics on.
- **Other devices still get their pop-up.** Keyboards, mice, trackpads, speakers (Beats speakers too),
  controllers and other headphones aren't announced in Apple's island, so Notchy still shows them (with their
  battery level).
- **Your timer, AI and agents can move into Apple's island** on macOS 27.3 or later, in builds with Live Activities.
  When macOS accepts them, Notchy hides its own copy while they're there. Notchy holds its copy back from the
  moment it asks, so there's no flash of both. If macOS doesn't accept one, or you dismiss it, Notchy shows it
  itself again. (macOS doesn't tell Notchy whether an accepted activity is really on screen.)
- **Something else that needs you still shows.** In those builds, if your timer is in Apple's island and an agent
  needs you, Notchy shows the agent beside the island, instead of hiding it.
- **Scores, your next meeting and lyrics show beside Apple's island** even while your timer, AI or agents are in it
  (in builds with Live Activities). Before, Notchy's own bar stayed empty whenever anything was in Apple's island.
- If macOS never answers a request, Notchy stops holding its copy back and shows it itself, so both may briefly show
  until macOS answers.
- FaceTime and call banners are ordinary notification previews (a ringing call looks the same as a missed one), so
  they still show in Notchy.
- Nothing changes on Macs without Apple's island.

## 1.20.1: no more repeat pop-ups

- **A device pops up once, not every time it reconnects.** iPhones drop off Bluetooth and rejoin all the time (that's
  Handoff at work), and each rejoin showed "iPhone connected" again, sometimes six times in two minutes. Each device now
  pops up at most once every ten minutes, and one that drops and comes straight back is the same visit.
- **AirPods that drop a moment after connecting no longer use up the next pop-up.** Take them out of the case, put
  them back a second later, and the next time you use them they still pop up. The same is true when a pop-up couldn't
  show (the notch was open): it only counts once you've actually seen it.
- **The same goes for everything else that pops up.** Plugging and unplugging the charger quickly combines into one
  pop-up showing where it ended up (and changes a few seconds apart still show each time). An agent that needs you pops
  up for every new approval or question, but not again when the same one flickers, and an agent that finishes a
  follow-up (or a retry) pops up again. A low battery reminder for the same level stays quiet for 30 minutes, even if
  you plug in briefly. A score the feed corrects and re-sends is announced once. "Agent finished" no longer pops
  up while an agent is still working.
- Disconnecting a Bluetooth device no longer triggers extra work in the background.

## 1.20.0: bigger tabs on any Mac

- **Bigger tab buttons for everyone.** The large tab buttons that Macs with a Dynamic Island already had (easier to
  see and click, with a slide-across-and-lift way to switch tabs) now work on every Mac. Turn them on in
  **Settings → Features → Notch → Tab buttons**: **Automatic** (the default), **Large** or **Standard**.
  Automatic uses Large on a Mac with a Dynamic Island and Standard on every other Mac, so nothing changes unless you
  choose it.
- On a Mac with a notch or without one, Large buttons sit on either side of the notch. If you have so many tabs on
  that they won't all fit there, they move to a row of their own under the top bar, so nothing is cut off.
- Standard is also available on a Mac with a Dynamic Island, if you prefer the smaller buttons there.
- On a Mac without a Dynamic Island, nothing changes while the setting is on Automatic: the open island and its window
  stay exactly the size they were.
- Fixed: pressing a tab right after you dropped files could show the drop tiles again.

## 1.19.1: clicks stay where you are

- Fixed: after an agent pop-up (like "Agent finished") had come and gone, clicking any empty spot in the notch
  switched to the Agents tab. Now a click only opens a tab while its pop-up is showing.

## 1.19.0: one Notchy after every update

- **Old copies go to the Trash.** After an update, any older Notchy left directly in Applications (for example
  "Notchy 2.app" from dragging a new download next to the old one) moves to the Trash, and a pop-up tells you.
  Click it to open the Trash; drag the app out to undo. Backups in a subfolder are never touched.
- Leftovers from an interrupted update are cleaned up too.
- Updates keep your settings, saved Claude key, T3 Code sign-in and permissions, as before.

## 1.18.1: security fixes

- **Removing a saved key really removes it.** After an update, macOS wouldn't let the new version delete an API key or
  T3 Code sign-in that an older version saved. Notchy now erases it instead, so **Disconnect** always works, with no
  password prompt.
- **Claude Code stays locked down.** Notchy stops a quick question if Claude Code reports any tool or MCP server at all,
  not just ones it knows about. It also no longer passes on settings that could point Claude Code at another server
  or account, and it won't run a `claude` program that anyone on your Mac could have replaced.
- **Safer meeting links.** The video-call button only opens https links from calendar invites.
- Releases now also check that the Live Activity part of the app is signed with Notchy's certificate.

## 1.18.0: More room for Apple’s Dynamic Island

- On a MacBook Pro with a PROLED XDR display, push the pointer to the very top center to open Notchy,
  even when a Live Activity is showing. You can still click the activity to use Apple’s controls.
- With macOS 27.3 and a build that includes Live Activities, the island can show a countdown, what AI is
  doing or how many agents need you. Open the activity to go straight to that tab. Chat text stays out of it.
- Tap the laptop icon in the menu bar to open or close Notchy without a mouse. To hide the icon, turn off
  **Settings → Features → Show Notchy in the menu bar**.
- Tabs share a rounded black panel with the compact island. The buttons are easier to tap and stay in place
  as you switch tabs. You can also slide across adjacent icons and lift to choose one.
- When a system card expands, Notchy can detect its clickable area even inside the menu bar. The whole panel
  moves below it, including pop-ups and live scores.
- Notchy finds the built-in display even when you’re working on another monitor. On a MacBook running macOS 27
  or later, you can change detection in **Settings → Features → Dynamic Island**. Choose **Automatic** to reset it.

## 1.17.0: to-do priorities

**New**
- **Priorities for your to-dos.** Hover over a to-do in the To-Do tab and click its flag to mark it Low, Medium or
  High (or right-click it to pick). Important to-dos rise to the top, and the flag gets brighter the more important it is.
  A new to-do you don't flag goes below the flagged ones, at the top of the unflagged group.
- Ask the AI to set it: "add pay rent, high priority". When you ask what's on your list, it mentions priorities too.

**Good to know**
- Your existing to-dos load exactly as they were, with no priority.

## 1.16.0: Claude Code for quick questions

**New**
- **Claude Code for quick questions.** If you have Claude Code installed on your Mac, Notchy now finds it and uses it
  to answer your questions with the account you already signed in with (usually your Claude plan), so you don't need T3 Code just to ask Claude something.
  Look for **Claude Code** in **Settings → Connections → AI**: it says *Found* or *Not installed*, and you can switch
  it off.
- It only answers questions: it can't open files, run commands or browse the web. Files and coding work still go to
  T3 Code or your API key. Timers, to-dos and calendar events still work, and always wait for your **Confirm**.
- Notchy never asks you to sign in to Claude. If Claude Code isn't signed in, Notchy passes that question to T3 Code,
  your API key or Apple's model (if you have one) and tells you to open Terminal and run `claude` once. Until then,
  Automatic skips Claude Code. If nothing else is set up, you see the same instruction as an error.
- Turn it off with **Use Claude Code for Claude questions** in **Settings → Connections → AI**; while it's off, Notchy
  doesn't run it at all. Your Claude Code settings and hooks aren't used for these questions, and an API key or
  Bedrock/Vertex setting Notchy inherits is ignored. Questions are billed to whatever you signed in to Claude Code
  with: a Claude plan, or a Console (pay-as-you-go) account.

## 1.15.0: live sports scores

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Live sports scores.** Follow your teams in **Settings → Features → Sports → Choose Teams…** (NFL, NBA, MLB, NHL,
  WNBA, college football and basketball, Premier League, La Liga, Bundesliga, Serie A, Ligue 1, MLS, Champions League,
  Formula 1 and cricket). While one of your teams plays, the notch shows the score on one line, like
  "BOS 3 – 2 NYR · 2nd 12:41". It sits below agents and the AI, and above music.
- A new **Sports** tab lists today's games for your teams: live, coming up (in your time zone) and finished.
- A short pop-up when a team you follow scores. Turn it off in **Settings → Features → Sports**.
- Notchy only asks ESPN for scores when it matters: the schedule every few hours, once when a game starts, and about
  every 45 seconds while your team is playing. It never checks scores if you follow no one, and pauses while your Mac
  sleeps. Opening **Choose Teams…** downloads that league's team list. No account is needed.

## 1.14.1: a brief that sticks to the facts

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- The daily brief's summary could mention a meeting, a waiting agent or rain that wasn't there. It now only mentions
  topics your brief has; if the on-device model brings up something else, Notchy shows the plain summary instead.

## 1.14.0: fits around Apple's Dynamic Island

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Changed (MacBook Pro with a Dynamic Island)**
- **Notchy slides below Apple's island.** When Apple's island grows (an open Now Playing, a call), Notchy's tabs
  and content start just under it instead of hiding behind it, and move back up when it shrinks.
- **Tabs sit beside Apple's island** in the top band, on either side of it. They only get their own row underneath
  when they don't fit beside it.
- **The open island fits what's in it.** Home is a single column and as tall as its content, and the island is only
  as wide as the tabs and Apple's island need (about 480 pt at its narrowest, instead of 640).
- **No more repeats.** Home no longer shows its own Now Playing card, because Apple's island already has one.

**Other Macs** (with a notch, or without) look and work exactly as before.

## 1.13.0: calendar days, weeks and months

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Browse your calendar:** the Calendar tab no longer stops at today and tomorrow. Use the arrows to go to the
  previous or next day, and press **Today** to come back.
- **Day, Week or Month:** pick a view under the date. Week lists each day with its events. Month is a grid with a dot
  on every day that has something on. Click a day in either to open it. Notchy remembers the view you chose.
- Past events fade. **Join** works in Day and Week; in Month, click a day first to open it, then join.

**Changed**
- When you browse the calendar, Notchy only reads the days you're looking at, and refreshes them when your calendar
  changes. (Home still reads today and tomorrow for the next-event line.)
- Two-finger swipes still switch tabs, even in the Calendar tab, so the arrows are how you move between days.

## 1.12.0: low battery reminders

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Low battery reminders.** When you're not plugged in, a pop-up appears in the notch at 20% (orange) and again at
  10% (red), once each until you plug in. Click it to turn on Low Power Mode: your Mac asks for your password, the
  same as in System Settings. If you cancel, Notchy opens **System Settings → Battery** instead.
- If Low Power Mode is already on, the reminder just says so.
- Turn them off in **Settings → Features → Battery reminders** (shown on Macs with a battery).

## 1.11.0: a shortcut button on Home

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **A shortcut button on Home**, in the empty space next to the quick toggles. It starts as **Ask AI**: click it and
  type your question. Choose what it does in **Settings → Features → Home → Shortcut button**: ask AI, talk to AI,
  start a focus timer, add a to-do, show today's brief, or none.

## 1.10.3: choose your weather city

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- **Settings → Features → Weather → Location** is now a switch between **Automatic** (your Mac's location) and
  **Choose a city**. The city search box used to be invisible, so it looked like you couldn't search.
- Searching tells you when no city matches, and a newer search always wins over a slower earlier one.
- If Notchy can't see your location, Settings says how to turn it on or to choose a city instead. **Choose a City** in
  the Weather tab opens the right Settings page.

## 1.10.2: notifications don't get in the way

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- While a notification is showing, you no longer have to wait for it to go away to use the notch. Move the pointer up
  past it into the notch: the notification closes and the notch opens. Pointing at the notification itself still keeps
  it on screen so you can click it.

## 1.10.1: one pop-up per notification

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- A notification that an app keeps re-sending now pops up in the notch only once. During a FaceTime call, the "move
  this call" offer used to come back every few minutes; now it shows once, like it does in Notification Center.
- Repeats don't fill up the Notifications tab either.

## 1.10.0: Developer mode for early testers

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Settings → Developer**, a members area for people helping us build Notchy. Ask the Notchy team for the password.
- Go back to any earlier version from **Settings → Developer → Versions**. Notchy reopens on that version and pauses
  automatic updates so it stays there. Press **Resume Updates** to turn them back on.
- Turn on **Get beta versions** to try new versions before everyone else. Betas arrive as regular updates.
- Leaving Developer mode turns betas off and automatic updates back on.

**Fixed**
- Turning off beta versions, or leaving Developer mode, takes back a beta that was already offered in Settings → About.
- You can't start installing a version while Notchy is still checking for updates.
- If going back to an earlier version doesn't finish, Notchy turns automatic updates back on the way they were.

## 1.9.3: agents stay small while they work

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Agents stay small while they work:** while your T3 Code agents run, the notch no longer drops down. A small green
  dot sits beside it instead (with a count if several are working). When an agent needs you, the notch drops down for
  a moment to say so, then the dot turns orange. Click it to open the Agents tab on that thread, with its approval or
  question ready to answer. To get the full line under the notch back, turn off
  **Settings → Features → Keep agents small while they work**.

## 1.9.2: tabs scroll up and down

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- Swiping sideways with two fingers now switches tabs everywhere on the island, including Bluetooth. Everything
  inside a tab scrolls up and down: files, apps, chips and answer buttons wrap onto new rows instead of scrolling
  sideways. Bluetooth devices stay in one row that you move by scrolling up and down.

## 1.9.1: no false "waiting for your approval"

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**Fixed**
- The notch no longer says **T3 is waiting for your approval** when a T3 Code agent is only watching something in
  the background (a pull request or a long-running command). It now speaks up only when an agent really needs an
  approval or an answer from you.

## 1.9.0: swipe between tabs

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Swipe between tabs:** swipe sideways with two fingers over the open island to switch tabs. Fingers moving left
  show the next tab. Scrolling up and down still scrolls inside the tab, and rows that scroll sideways keep scrolling.

## 1.8.0: made for the MacBook Pro with a Dynamic Island

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **Works with Apple's Dynamic Island** on the MacBook Pro with a PROLED XDR display. Notchy no longer covers
  Apple's island:
  - When open, Notchy's tabs sit in their own row under Apple's island, so none of them are hidden behind it.
  - Timers, agents, the AI and pop-ups appear on either side of Apple's island, and make room when it grows (for
    example while music plays).
  - Apple's island shows music, volume and brightness, so Notchy doesn't show them a second time.
    If **Show the current lyric under the notch** is on, the lyric still appears under Apple's island.
  - When nothing's happening, Notchy stays out of the way. Push the pointer to the top center of the screen to open it.

**Other Macs** work exactly as before.

## 1.7.2: Keep Awake fix

**Fixed**
- **Keep Awake Indefinitely** with Amphetamine no longer shows "Amphetamine could not understand the message received
  from AppleScript". It now starts a session with no end time.
- Asking the AI to keep your Mac awake without saying how long now keeps it awake until you stop it, instead of using
  Amphetamine's default length.

## 1.7: a new website, docs and a safer way to build Notchy

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

Notchy itself works the same as 1.5 (it includes everything from 1.5). This release is about the website and how
Notchy is built:

- **New website:** every feature with a real, readable screenshot; tap one to see it full size. Faster to load, and it
  works well on phones.
- **Developer docs** on the website explain how the AI, T3 Code and permissions connect.
- **Every change is checked before it ships:** automatic builds, tests, website speed checks and code review run on
  every proposed change.
- **Contributor guide** (`CONTRIBUTING.md`, `CLAUDE.md`): who Notchy is for, design rules, security and performance.

## 1.5: AI that acts, voice and a daily brief

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New**
- **AI actions:** ask the AI to set a timer, start a Pomodoro, add or check off to-dos, add a calendar event, or switch
  Dark Mode and Keep Awake, and it does it, with Undo. It can also look up your agenda, to-dos, weather and daily brief.
  By default it acts right away; turn on **Ask before acting** in Settings to confirm each action, or turn actions off.
- **Voice:** hold **Right ⌘** anywhere, speak, and let go to ask. Speech is turned into text on your Mac. There's also a
  mic button in the AI tab.
- **Daily brief:** the first time you open the notch each morning, the Home tab shows today's meetings, the weather,
  to-dos and timers, what your agents did overnight and the notifications you missed, with a one-line summary written
  on your Mac. **Brief me** in the AI tab brings it back.

**Set up once**
- **Allow All** on Settings → Permissions asks for everything your tabs need in one go (calendar, microphone and
  speech recognition, automation, Accessibility), so features don't stop to ask later. New installs reach it from the
  welcome window; updating shows a one-time "finish setup" pop-up.

**Security**
- `notchy://ask` links now only fill in the question; nothing is sent until you press Send. Text from a link never goes
  to Claude via T3 Code, and actions it leads to need confirming.
- Notchy's chats in T3 Code now run in T3 Code's approval-required mode: Claude asks before running commands or
  changing files, right in the chat.
- Actions need confirming whenever outside content is involved (dropped files, web pages, T3 Code replies).
- Links in AI answers only open web and email addresses. The T3 Code token only goes to T3 Code on your Mac and now
  lasts 30 days.

**Performance**
- The new features add nothing at idle: voice only watches one modifier key and creates its audio engine when you talk,
  and the brief is put together once a day.


## 1.4: The AI notch

**Install:** download **Notchy.dmg**, drag Notchy into Applications, then click **Open Anyway** in System Settings →
Privacy & Security the first time. On 1.3 or later? Notchy offers this update itself.

**New: AI in your notch**
- A new **AI** tab: ask anything from the top of your screen and watch the answer stream in, with three engines:
  - **On-device:** Apple's built-in model answers quick questions for free, privately and offline (macOS 26 with
    Apple Intelligence).
  - **Claude via T3 Code:** files and harder questions go to Claude on the plan you already use in T3 Code. No API
    credits needed, and every chat is saved as a thread in a "Notchy" project in T3 Code.
  - **Claude API:** connect an Anthropic API key (or an `ant auth login` sign-in) for Claude with web search and
    sources, billed by Anthropic.
- **Automatic** picks for you: quick questions on-device, files and bigger questions to Claude. **Ask Claude instead**
  re-asks an on-device answer with Claude.
- **Ask about files:** drag files onto the notch and drop them on the new **Ask AI** tile. Images, PDFs, text and code
  files, and folders all work with Claude; the on-device model reads short text files.
- **Live activity:** close the notch and keep working. It shows *"Claude is searching the web"*, then the answer as it
  arrives, and a pop-up when it's done.
- `notchy://ask?q=…` asks from Shortcuts or Raycast.

**New: answer T3 Code from the notch**
- When an agent wants to run a command or change files, approve it (once or for the session) or decline it in the
  Agents tab without opening T3 Code.
- When an agent asks you a question, pick an option or type your own answer right there.
- Pop-ups now say whether an agent needs an approval or has a question, and clicking one opens that thread.
- Notchy uses its own access token from T3 Code, kept in your keychain and only sent to T3 Code on your Mac. Revoke
  it in Settings → Connections → T3 Code.

**Improved**
- The island stays open while you're typing in the AI or Agents box, until you click somewhere else.

**For developers**
- New [developer docs](https://rishidil.github.io/notchy/docs/) on the website: architecture, the AI engines, the T3
  Code integration and every connection Notchy makes.
- A test suite: `./scripts/test.sh`, plus opt-in live tests for the on-device model, T3 Code and the Claude API.

Requires a Mac with Apple silicon and macOS 14 or later.

## 1.3.1

- Much lower CPU use (pointer sampling instead of mouse monitors, timers paused while the display sleeps, a lighter
  T3 Code connection), efficiency mode and anonymous diagnostics.
- Optional always-visible logo on Macs without a notch.
- File drags work from any tab.

## 1.3

- T3 Code agents tab and live activity (including waiting for approval), in-app updates, the directional
  volume/brightness sweep, battery always visible, and a notarization-ready release build.
