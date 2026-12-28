import type { Metadata } from "next";
import { Geist_Mono } from "next/font/google";
import { Footer } from "@/components/site/footer";
import { Nav } from "@/components/site/nav";
import { SITE } from "@/lib/site";

// The docs are full of code, so this page preloads the mono font (the landing page doesn't need it early).
const geistMono = Geist_Mono({ variable: "--font-geist-mono", subsets: ["latin"] });

const TITLE = "Developer docs — Notchy";
const DESCRIPTION =
  "How Notchy works: the app's architecture, its AI engines (Apple on-device, Claude Code, Claude via T3 Code, Claude API), the T3 Code integration, every network connection, and how to build and test it.";

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  alternates: { canonical: `${SITE.url}docs/` },
  openGraph: {
    type: "article",
    url: `${SITE.url}docs/`,
    siteName: SITE.name,
    locale: "en_US",
    title: TITLE,
    description: DESCRIPTION,
    images: [{ url: SITE.shareImage, width: 1200, height: 630, alt: SITE.shareImageAlt }],
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: DESCRIPTION,
    images: [{ url: SITE.shareImage, alt: SITE.shareImageAlt }],
  },
};

const repo = SITE.githubUrl;
const src = (file: string) => `${repo}/blob/main/Sources/NotchIsland/${file}`;

const toc = [
  { id: "overview", label: "Overview" },
  { id: "architecture", label: "Architecture" },
  { id: "ai", label: "AI engines" },
  { id: "actions", label: "AI actions" },
  { id: "voice", label: "Voice & daily brief" },
  { id: "security", label: "Security model" },
  { id: "t3", label: "T3 Code integration" },
  { id: "connections", label: "Connections" },
  { id: "storage", label: "What's stored where" },
  { id: "automation", label: "URL automation" },
  { id: "build", label: "Build, test & release" },
  { id: "contribute", label: "Extending Notchy" },
];

function H2({ id, children }: { id: string; children: React.ReactNode }) {
  return (
    <h2 id={id} className="border-t border-white/[0.06] pt-10 text-2xl font-semibold tracking-tight first:border-0 first:pt-0">
      {children}
    </h2>
  );
}

function H3({ children }: { children: React.ReactNode }) {
  return <h3 className="mt-8 text-lg font-semibold">{children}</h3>;
}

function P({ children }: { children: React.ReactNode }) {
  return <p className="mt-4 leading-relaxed text-muted-foreground">{children}</p>;
}

function C({ children }: { children: React.ReactNode }) {
  return <code className="rounded bg-white/10 px-1.5 py-0.5 font-mono text-[0.85em] text-foreground [overflow-wrap:anywhere]">{children}</code>;
}

function Pre({ children }: { children: string }) {
  return (
    <pre className="mt-4 overflow-x-auto rounded-xl border border-white/[0.08] bg-black/40 p-4 font-mono text-[13px] leading-relaxed text-foreground/90">
      {children}
    </pre>
  );
}

function UL({ children }: { children: React.ReactNode }) {
  return <ul className="mt-4 list-disc space-y-2 pl-5 leading-relaxed text-muted-foreground marker:text-white/30">{children}</ul>;
}

function Table({ head, rows }: { head: string[]; rows: React.ReactNode[][] }) {
  return (
    <div className="mt-5 overflow-x-auto rounded-xl border border-white/[0.08]">
      <table className="w-full min-w-[640px] text-left text-sm">
        <thead className="bg-white/[0.04] text-foreground">
          <tr>{head.map((h) => <th key={h} className="px-4 py-2.5 font-semibold">{h}</th>)}</tr>
        </thead>
        <tbody className="divide-y divide-white/[0.06] text-muted-foreground">
          {rows.map((r, i) => (
            <tr key={i} className="align-top">{r.map((c, j) => <td key={j} className="px-4 py-2.5">{c}</td>)}</tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function Src({ file }: { file: string }) {
  return (
    <a href={src(file)} target="_blank" rel="noreferrer" className="font-mono text-[0.85em] text-foreground underline decoration-white/30 underline-offset-4 [overflow-wrap:anywhere] hover:decoration-white">
      {file}
    </a>
  );
}

function Flow({ steps }: { steps: string[] }) {
  return (
    <ol className="mt-5 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
      {steps.map((s, i) => (
        <li key={s} className="flex gap-3 rounded-xl border border-white/[0.08] bg-white/[0.025] p-3 text-sm text-muted-foreground">
          <span className="flex size-6 shrink-0 items-center justify-center rounded-full bg-white/[0.08] text-xs font-semibold text-foreground">{i + 1}</span>
          <span className="min-w-0 [overflow-wrap:anywhere]">{s}</span>
        </li>
      ))}
    </ol>
  );
}

export default function DocsPage() {
  return (
    <>
      <Nav />
      <main className={`${geistMono.variable} mx-auto w-full max-w-6xl flex-1 px-4 py-14 sm:px-6 sm:py-20`}>
        <div className="max-w-3xl">
          <p className="text-sm font-medium text-[#d97757]">Developer docs</p>
          <h1 className="mt-3 text-4xl font-semibold tracking-[-0.03em] sm:text-5xl">How Notchy works</h1>
          <p className="mt-5 text-lg leading-relaxed text-muted-foreground">
            A high-level tour for developers: how the app is put together, how the AI engines and the T3 Code
            integration work, and exactly what Notchy connects to. The source is{" "}
            <a href={repo} target="_blank" rel="noreferrer" className="text-foreground underline decoration-white/30 underline-offset-4 hover:decoration-white">on GitHub</a>{" "}
            under the MIT license.
          </p>
        </div>

        <div className="mt-14 grid gap-12 lg:grid-cols-[200px_minmax(0,1fr)]">
          <nav className="hidden lg:block">
            <ul className="sticky top-24 space-y-1 text-sm">
              {toc.map((t) => (
                <li key={t.id}>
                  <a href={`#${t.id}`} className="block rounded-md px-2 py-1 text-muted-foreground transition-colors hover:bg-white/[0.04] hover:text-foreground">
                    {t.label}
                  </a>
                </li>
              ))}
            </ul>
          </nav>

          <article className="min-w-0 max-w-3xl space-y-0">
            <H2 id="overview">Overview</H2>
            <P>
              Notchy is a single native macOS app written in Swift with SwiftUI and AppKit, built with Swift Package Manager.
              It has no third-party dependencies. It runs as a background (menu-bar style) app with no Dock icon, draws a
              transparent panel over the notch, and grows that panel into live activities and an expanded island with tabs.
              While Settings is open it shows in the Dock with its own menu bar; when Settings closes, or the island closes
              after you typed in it, <Src file="AppFocus.swift" /> gives the menu bar and keyboard back to the app you were using.
            </P>
            <UL>
              <li>Requires Apple silicon and macOS 14+. The on-device AI engine needs macOS 26 with Apple Intelligence.</li>
              <li>Each feature starts only the services it needs, and Notchy asks only for the permissions your features need.</li>
              <li>
                <Src file="IslandDisplay.swift" /> checks the built-in display first, even when another screen has
                focus. It recognizes the <a className="underline" href="https://support.apple.com/en-us/108052">PROLED XDR
                models</a> (<C>Mac17,10</C> through <C>Mac17,13</C>). For unlisted models, it checks for both Multi-Touch
                and a camera cutout using <a className="underline" href="https://developer.apple.com/documentation/appkit/nsscreen">NSScreen</a>.
                On MacBooks with macOS 27 or later, <strong>Settings → Features → Notch → Dynamic Island</strong> lets you
                override Automatic with On or Off. The override only applies to the built-in screen. The top band
                follows the taller of the camera safe area and the menu bar (capped at 48 points): on a 14-inch
                MacBook Pro with M5 Pro and macOS 27 that&apos;s 45 points, so the title, battery and gear sit inside it.
              </li>
              <li>
                Apple’s <a className="underline" href="https://developer.apple.com/videos/play/tech-talks/111467/">Live
                Activities APIs</a> let Mac apps publish an activity on macOS 27.3 and later. With the 27.3 SDK
                or newer, <C>./build.sh</C> signs and embeds a WidgetKit extension. Releases so far are built without it (the release
                runner hasn&apos;t had the 27.3 SDK; <C>release.yml</C> picks it up once it does), so they use the local layout. <Src file="NativeIsland.swift" />{" "}
                publishes one status at a time. A timer comes first, then agents waiting for you, AI progress and
                running agents. Only a deadline, paused time, phase or counts reach the extension. Opening the
                activity takes you to the matching tab. If a background start fails, right-click Notchy and choose{" "}
                <strong>Show in Dynamic Island</strong>. Older builds and dismissed activities use the local layout.
                Who shows what lives in one table, <Src file="IslandOwnership.swift" />: Apple’s island owns music,
                volume and brightness, and AirPods or Beats headphones connecting, so Notchy hides its own (other devices,
                speakers included, and call banners stay Notchy’s). A Live Activity hides Notchy’s copy while macOS has it or is being
                handed it (<Src file="IslandActivity.swift" /> reports the one in flight, for at most three
                seconds), and a rejected or dismissed one falls back to Notchy. macOS doesn’t report whether an
                accepted activity is really visible. Without Apple’s island nothing changes.
              </li>
              <li>
                Apple’s APIs don’t report the bounds of the island.{" "}
                <Src file="DynamicIsland.swift" /> checks visible window positions and sizes. When macOS draws the
                island inside a transparent window covering the display, Notchy uses{" "}
                <a className="underline" href="https://developer.apple.com/documentation/appkit/nswindow/windownumber(at:belowwindowwithwindownumber:)">AppKit hit testing</a>{" "}
                to find the clickable edges without sending clicks, reading titles or capturing the screen. If
                neither measurement is available, it allows for a compact island or a wider Now Playing pill.
              </li>
              <li>
                Measuring is cheap but not free, so the regular measurement is slow (every 0.4 s with the panel
                open, 0.8 s with a live activity, never when idle). Volume and brightness can’t wait for it: Apple’s
                island grows for them right away. <Src file="AppleHUDHandover.swift" /> starts a short burst on the
                change itself: the CoreAudio volume listener, or DisplayServices’ private brightness change
                notification (about 10 ms after a change; the old 0.5 s brightness poll is now a 2 s backstop).
                Neither needs a permission. If Accessibility is already allowed (for hold-to-talk), a listen-only
                monitor for the media keys also starts it on the key press itself, even at full volume or
                brightness; Notchy never asks for Accessibility just for this. The burst measures every 33 ms while
                Apple’s island moves and every 100 ms while it holds still, follows it back and stops, at most four
                seconds after the last change. Apple’s island at rest is the smallest regular reading of the last
                three seconds, so a change reported after Apple’s HUD is already up still slides back on time. The
                change itself lays out the size Apple’s island grew to last time, in the same turn, before measuring:
                a key press always (the size is forgotten if a press from rest doesn’t grow it), a change event while
                its last guess came true (one that Apple’s island didn’t show, such as auto-brightness or Control
                Center, stops event guesses until Apple’s island grows for one again). The same burst starts when the
                charger is plugged in or out (IOKit’s power-source notification, for Apple’s charging pill) and when
                AirPods or Beats headphones connect (IOBluetooth, for Apple’s card), each with its own remembered
                size, so Notchy’s live activity is never drawn under them. These moves use a quicker spring (<C>NotchViewModel.handoverSpring</C>) so both islands
                move together.
              </li>
              <li>
                On a Dynamic Island display, the panel uses the status bar window level so the menu bar doesn’t
                intercept its buttons. Visible controls accept taps regardless of pointer position. The native island
                stays above the black background. With <strong>Large</strong> tab buttons (the Automatic choice here), tabs have
                38-point targets and move to a second row when needed.
                The enabled tabs determine the width so changing tabs leaves the buttons in place. Sliding across
                adjacent icons previews a tab until you lift. Lifting outside the group cancels the gesture.
                A finger has no hover, so a touch never counts as the pointer resting on the island: after the last
                touch it closes by itself in five seconds (unless you&apos;re typing in it, a menu is open, or it was
                opened with the menu bar button, which keeps it open until a second tap), a tap in another app closes
                it, and swiping up on the open island closes it at once, like iPhone (not from inside a list that
                scrolls). Fingers are read as direct <C>NSTouch</C>es in <C>NotchPanel.sendEvent</C> and through an{" "}
                <C>NSPanGestureRecognizer</C> limited to direct touches with no mouse buttons, on the canvas around the
                SwiftUI view, that begins only for mostly vertical drags (on a Mac17,13 a finger drag reaches the window
                only that way; putting it on the hosting view and allowing direct touches there took every tap from
                SwiftUI) (<Src file="TouchGestures.swift" />). A tap that opens the island with the pointer elsewhere
                counts as a finger too, and while the island is used by touch the pointer being elsewhere never closes
                it. Mouse events with the touch subtype are ignored: <C>scripts/touch-probe</C> showed trackpad clicks
                carry it. To see what fingers do, run with <C>NOTCHY_TOUCH_LOG=&lt;path&gt;</C>: it logs events,
                recognizer states, touch phases, hover changes and every close with its reason (no personal data). A finger whose lift never arrives is let go after a second of silence
                with no button down. One-finger sideways drags belong to sliders and rows, so they never switch tabs. The laptop button opens Notchy without hovering. Hide it in <strong>Settings → Features → Notch → Show Notchy
                in the menu bar</strong>. See Apple’s{" "}
                <a className="underline" href="https://developer.apple.com/videos/play/tech-talks/111456/">Design for touch on Mac</a>.
              </li>
              <li>
                Pushing the pointer into the top four points above the island opens Notchy even during a Live
                Activity. Clicks and drops in the middle pass through to macOS. Notchy moves its panel
                8 points below the detected bottom edge. It checks the window list on display changes, when the
                pointer reaches the top edge, and while visible (every 0.4 seconds when open or 0.8 seconds for a
                live activity). Polling stops when hidden or asleep. While the island shows, the panel takes clicks
                and touches (a touch doesn’t move the pointer first), so its window is sized to the island itself:
                it grows before the island animates open and shrinks once it has settled
                (<C>NotchViewModel.islandWindowFrame</C>). The window only changes how much of the island shows: the SwiftUI
                view sits inside it at a fixed canvas size, pinned to the top center (<C>IslandCanvasView</C>), so resizing the
                window never resizes or moves what&apos;s drawn. The window is fitted in a run-loop block (<C>BeforeDraw</C>), so it
                has grown before SwiftUI draws the change, whatever made it. The only transparent space it covers is the gap
                above an island that has slid below a large Apple island, and only while it shows. Switching desktops holds the layout
                still until Apple’s island measures the same twice (<C>SpaceSwitchHold</C>). To try the
                layout, run{" "}
                <C>Notchy --demo --snapshots /tmp/shots -simulateDynamicIsland YES</C> with an existing output folder.
                Add <C>-simulateDynamicIslandExpanded YES</C> for a simulated 330 × 190 point card.
              </li>
              <li>Background work is coalesced and pauses while the display sleeps; an efficiency mode halves it if CPU use climbs.</li>
            </UL>

            <H2 id="architecture">Architecture</H2>
            <P>Three layers, all on the main thread except for I/O, which runs on background queues and hops back:</P>
            <Table
              head={["Layer", "What it does", "Key files"]}
              rows={[
                ["Window", "A borderless, non-activating panel above the menu bar. Samples the pointer on a light timer (not every mouse event), passes clicks through outside the island and detects file drags. While a press moves near the top center (and the drag pasteboard hasn't changed, as with Finder), a temporary AppKit drop target arms there, follows the expanding panel and reads the files from the drag session on release; it comes down on mouse-up, when the drag leaves, or for any other kind of drag. It takes the keyboard only while open on a tab with a text field, and lets go by ordering out and back in (resignKey() alone does nothing).", <Src key="w" file="NotchWindowController.swift" />],
                ["Focus", "Notchy is an accessory app. While Settings is open it switches to a regular app with a standard menu (Notchy, Edit, Window). Whenever it is active with nothing on screen (Settings, a file picker or AirDrop finished, or 1.5 s after Show in Dynamic Island in Live Activities builds, unless another app took over), it hands activation back to the last app you used. Minimized Settings still counts as open. Event-driven: app-switch, window-close and sharing callbacks only, no polling. Quit only acts while Notchy is in front; Close and Minimize never act on the island.", <Src key="f" file="AppFocus.swift" />],
                ["View model", "One ObservableObject: expanded/collapsed state, which live activity wins, tabs, sizes, drop actions, URL commands. Merges every service's changes into one publisher.", <Src key="v" file="NotchViewModel.swift" />],
                ["Views", "The notch shape, collapsed live activities, the expanded tabs and Settings.", <span key="s"><Src file="NotchViews.swift" />, <Src file="ExpandedViews.swift" />, <Src file="HomeShortcut.swift" /> (the Home button; set in Settings → Features → Home → Shortcut button), <Src file="TabStyle.swift" /> (tab button size; set in Settings → Features → Notch → Tab buttons), <Src file="IslandLook.swift" /> (Black or Liquid Glass; set in Settings → Features → Notch → Look. <C>IslandSurface</C> draws Apple&apos;s glass on macOS 26 and later, keeps the strip around the camera black and falls back to black with Reduce transparency; while glass is drawn the panel keeps an active appearance, or macOS would draw the glass flat and gray; this changes only how it&apos;s drawn, not keyboard focus), <Src file="FeatureTabs.swift" />, <Src file="AssistantTab.swift" />, <Src file="SettingsView.swift" /></span>],
                ["Home tiles", "Home is a list of tiles (now playing, calendar, switches, weather, agents…), each at a size it supports: Small (1×1), Medium (2×1), Large (2×2), Wide (a full row) or Tall (a full row, two rows high, only where a tile needs it), packed on a 4-column grid. Packing is dense first fit: each tile, in order, takes the first free spot that fits it, rows top to bottom, columns left to right. A row is as tall as its tallest tile: 48 pt for cards and the labelled switches, less for rows of bare controls (28 pt sliders, the apps); rows and columns are 8 pt apart, cards pad 10 pt and every control is at least 28 × 28 pt (HomeControls.swift: HomeSwitchButton, whose label never clips because each tile measures it and puts the disc above the label when it doesn't fit beside it, and FillSlider, which also follows up-and-down scrolls over it through a local scroll monitor that exists only while it's on screen and reads each trackpad gesture once from its first few points (FillSliderGesture): an up-and-down one sets the level and is kept from the Home grid, momentum included, and a sideways one passes on untouched, so tab swipes still work). While the morning brief shows and the whole card would leave the grid too little room (a notch Mac's standard layout), the brief is drawn as one 34 pt line (briefIsCompact); a grid that still scrolls fades its bottom 16 pt. While Home is open, only four things redraw on a clock: the calendar tile each minute (TimelineView .everyMinute, so the countdown and Join keep up), a running timer each second (never while paused), now playing's progress bar each second while music plays, and Keep Awake's time left each minute it changes. Layouts are saved as versioned JSON and validated tile by tile on load (unknown tiles, sizes and duplicates are dropped; unreadable data means the standard layout). Each kind lists the sizes it offers (HomeTileKind.sizes), and a saved tile at a size it no longer offers snaps to the nearest one (in every saved layout, since each is read through HomeLayout.decode). What a tile shows at each size lives in HomeTileFaces.swift: pure views fed by plain models (no services), so the island (HomeTileView, models built from the services) and the builder's preview (HomeSampleTile, fixed samples) draw the same faces. Their buttons send a HomeTileAction through the environment; NotchViewModel.performHomeTileAction checks and runs it (tabs only if enabled, Join only for http(s) links, timer lengths clamped). A Small tile is one button. Cards are always their cell's size: content that needs more height takes some of the padding (HomeCardInset), and a test checks every face at every size fits. Tiles that would be empty either hide (the default where empty is common) or say something useful: Calendar's free day and Allow calendar, the timer's quick starts, To-dos' All done. With nothing saved (or a layout saved as the standard one), Home shows the standard layout (HomeLayout.standard: Calendar, weather and timer, switches and Ask AI, the sliders, apps; plus now playing on notch Macs; weather only while the Weather tab is on, so nobody who never asked for weather is asked for Location). Try every tile at every size with --demo --show home-gallery-0 (then -1, -2 and so on). Medium and Small keep their compact Home. Try a custom one with --demo --show home-custom. Settings → Home (the Home builder, also opened by Home's Edit button) edits a draft: pure value edits through the same validation, so the draft is always drawable; Save hands it to Home (the standard layout is saved as nothing, so a better default still arrives), Revert and Reset to default only change the draft. Its preview is the island's real width at Large, drawn with fixed sample data (no services, no timers), with a line where Home starts to scroll. It packs only the tiles the notch shows right now (the same HomeGrid.visibleTiles filter, fed by NotchViewModel.homeTilesNow), and lists the hidden ones with a plain reason, so after Save the notch looks like the preview. A Weather, Agents or Sports tile on Home runs its service even with its tab off (featureServices): with the tab on it keeps itself up to date as always; for the tile alone it loads once, then polls only while Home is on screen and stops when the island closes, so idle stays idle. Location counts as needed in Settings → Permissions by the same rule. The switches row is a container: it saves which switches it holds, in order (layout version 2; version 1 rows hold every switch), a Small switch tile dropped on it joins it (its own tile goes), and a switch dragged out gets a Small tile. Each switch is in one place: HomeLayout.validated takes a switch with its own Small tile out of the row, and edits that put one in the row remove its Small tile first. The apps tile's apps are the app shelf's own list (AppShelf), edited in the draft and written on Save (HomeBuilderStore.save writes only the parts that changed). Adding stops at 40 apps (HomeAppList.maxApps) and says how many didn't fit; a longer list from an older Notchy is kept whole. Drags are read strictly (notchy.home.* text only), so text dropped from other apps is ignored. The draft lives in the Settings window's controller, so unsaved edits survive switching pages and closing Settings until Notchy quits. --demo --snapshots renders it offscreen as settings-home and settings-home-editing. Several named layouts (HomeLayoutSet: at most 8, names cleaned, unique and at most 30 characters, ids letters, digits and dashes) are saved as versioned JSON under homeLayouts, each layout's tiles in the same format as a single layout (version 2) and read back through HomeLayout.decode, so the same validation applies; the first read moves an older single saved layout into \"Everyday\" (fixed id everyday), and every save also writes the layout in use to the old key so a downgrade still shows it (and a layout edited there is adopted back into the layout in use). The builder edits the layout picked above it (Save, the hidden-tile list and the switches row all act on it; the apps tile's apps are the app shelf's, shared by every layout); switching the layout in use from anywhere saves through homeLayoutDefaults and re-runs applyFeatureState, so a layout's Weather, Agents or Sports tile starts its service; Home's Edit row shows a layout menu when there are two or more. Two App Intents switch the layout in use: Set Notchy Home layout (Shortcuts) and a SetFocusFilterIntent (System Settings → Focus → Add Filter). Both take a HomeLayoutEntity whose query lists only the saved layouts, refuse unknown ids, and can't edit anything; the Focus filter remembers the layout from before and restores it when the Focus ends, unless the person picked one meanwhile. Without Xcode there's no metadata processor, so build.sh runs scripts/appintents-metadata.sh: swiftc -typecheck -emit-const-values-path dumps the App Intents types, and scripts/appintents_metadata.py checks them against what it expects (exact type set, mangled names, literal titles, entity parameters only) and writes Contents/Resources/Metadata.appintents, failing the build on any mismatch. There's no public, permission-free way to read which Focus is on (INFocusStatus only says on or off and needs an entitlement), so Focus works through the filter and Shortcuts, not by polling.", <span key="h"><Src file="HomeTiles.swift" /> (model, packing, validation), <Src file="HomeTileViews.swift" />, <Src file="NotchViewModel+Home.swift" />, <Src file="HomeBuilder.swift" /> (the draft), <Src file="HomeBuilderPage.swift" /> (Settings → Home), <Src file="HomeLayoutSet.swift" /> (layouts), <Src file="HomeLayoutIntents.swift" /> (Shortcuts and Focus)</span>],
                ["Services", "One class per feature (music, calendar, weather, timers, Bluetooth, agents, AI…), each an ObservableObject started and stopped by the view model.", <span key="x"><Src file="AssistantService.swift" />, <Src file="AgentsService.swift" />, <Src file="MusicController.swift" />, …</span>],
                ["Calendar accounts", "Every calendar is read through EventKit, so Google, Microsoft (Outlook.com, Microsoft 365, Exchange), iCloud and any other account added in System Settings → Internet Accounts shows up with no sign-in, OAuth or network call from Notchy. Settings → Connections → Calendar accounts marks Google and Microsoft as connected from each calendar's account, classified once on the fetch queue (CalendarService.accountKind: an Exchange account is Microsoft first; otherwise whole words or email domains decide: google, gmail or @gmail is Google; outlook, microsoft, hotmail, office 365 or @outlook, @hotmail, @live, @msn is Microsoft). The name only picks that label; it never acts.", <Src key="ca" file="SystemServices.swift" />],
              ]}
            />
            <P>
              <strong className="text-foreground">Live activities</strong> are picked by priority in{" "}
              <C>NotchViewModel.activity</C>: short-lived pop-ups (HUD, notifications, toasts) first, then a running timer,
              an agent waiting for you, the AI working on an answer you aren&apos;t looking at, running agents, a live game of a team
              you follow, music, and an upcoming meeting. Agents are compact by default (<C>agentsCompact</C>, Settings → Features → Notch → Keep agents
              small while they work): a dot beside the notch at its normal height, green while working and orange when
              one needs you, with the needs-you moment shown as a pop-up. Opening the island while one needs you goes
              straight to its request on the Agents tab. With the setting off, agents show a line under the notch. With a Dynamic
              Island, <C>NotchViewModel.largeLineBelow</C> (pure and tested) keeps steady activities (agents, the AI answering,
              a live score as <C>SportsGame.compactScore</C>, shown only if <C>SportsLine.scoreFits</C> its side slot at 9.5 pt or
              more, never cut off) on one line beside Apple&apos;s pill, using
              Medium&apos;s snug side slots; Medium drops its score line there too (<C>MinimalLayout.rowHeight</C> with{" "}
              <C>dynamicIsland</C>). <C>agentsKeptSmall</C> ignores <C>agentsCompact</C> there and Settings hides the switch.
              The capsule is as tall as Apple&apos;s pill: <C>DynamicIsland.overlayIsland</C> also probes the pill&apos;s top
              edge (<C>Measurement.top</C>), and <C>NotchViewModel.capsuleInsets</C> fits the shape to it (half a point higher,
              so it always covers Apple&apos;s pill), with a 3 pt inset until it&apos;s measured or when a reading fails. The
              shape&apos;s insets animate with its radii. Only notifications, pop-ups,
              &quot;Timer finished&quot;, a device&apos;s name, voice and the lyric keep a slim line. On-screen demo runs
              (<C>--demo --show</C>) measure Apple&apos;s real island so this can be checked; hidden renders don&apos;t.
            </P>
            <P>
              <strong className="text-foreground">Notch size</strong> (<Src file="MinimalNotch.swift" />,{" "}
              <Src file="MinimalClosedViews.swift" />, <Src file="MinimalOpenViews.swift" />,{" "}
              <Src file="MinimalSettings.swift" />) is <C>NotchSize</C>: Large (everything above, unchanged), Medium and
              Small, chosen in Settings → Notch size. Medium and Small are not a scale factor. They draw live activities
              their own way (an icon beside the notch and a short number; Small drops a slim line under the notch only for text pop-ups and &quot;Timer finished&quot;, Medium
              only for notifications, pop-ups, scores, lyrics and what you&apos;re saying) and the open panel with a
              narrower width, less padding, a compact Home and Timer and, at Small, a single column with the tabs in a
              row of their own. <C>MinimalConfig</C> (pure and tested) holds the size and, per size, which{" "}
              <C>NotchActivityKind</C>s may show and which tabs appear. <C>NotchViewModel.activity</C> first applies <C>IslandOwnership</C> (nothing
              Apple&apos;s island shows appears here, at any size), then removes the kinds the size hides before choosing by
              priority, so the next one in line shows. <C>show(_:for:)</C> checks the same two things in that order; it returns{" "}
              <C>true</C> for a pop-up that was shown or that the size hides on purpose (so a score or device doesn&apos;t keep
              coming back), and <C>false</C> only when Apple&apos;s island owns it. Settings lists no switch for a kind that
              <C>IslandOwnership</C> gives entirely to Apple&apos;s island (<C>MinimalConfig.coveredByAppleIsland</C>: music, volume
              and brightness), while Devices connecting stays because other devices still pop up in Notchy; activities that need a tab (agents, scores) need that tab on, and turning one on adds the tab. Hold-to-talk
              always shows, and so do pop-ups that answer something you just did (<C>NotchActivityKind.feedback</C>, no switch in
              Settings) and volume and brightness while Notchy replaces Apple&apos;s own pop-up. Medium and Small follow Large
              for the AI tab until you change that size&apos;s own tabs (<C>MinimalConfig.defaultTabs</C>; ticking an activity whose tab is
              already there changes nothing); after that the size keeps its own AI choice, so turn AI off there too. With it off, <C>VoiceService.canListen</C> stops hold-to-talk before it listens and{" "}
              <C>showAIOffNotice</C> answers a <C>notchy://ask</C> link, so input is never dropped silently. Tabs follow the order
              from Settings → Tabs. Type is
              never under 9.5 pt. The choices live in UserDefaults (<C>notchSize</C>, <C>minimalActivities.&lt;size&gt;</C>,{" "}
              <C>minimalTabs.&lt;size&gt;</C>). With a Dynamic Island, Medium and Small use <C>IslandLayout.panelWidth(size:)</C>: a narrower panel
              that still keeps the middle of the top band clear (and slides below Apple&apos;s island), with Small&apos;s tabs
              always in a row of their own. To see each size, run{" "}
              <C>Notchy --demo --snapshots /tmp/shots --sizes</C>. Snapshots can&apos;t capture Liquid Glass (the window
              server draws it), so to check the glass look run <C>Notchy --demo --glass --show tab-home,notification</C>: it
              shows each demo state on the real screen for five seconds, with sample data and nothing saved. Each state
              starts from a timer, so it runs in the same order as a click. <C>apple-hud</C> plays Apple&apos;s volume indicator
              through the real hand-over (with Apple&apos;s island read from a script). To measure motion, add{" "}
              <C>NOTCHY_MOTION_PROBE=1</C>: the island&apos;s window is tinted red so a screen recording shows its edges, and
              window changes and main-thread stalls over 12 ms are logged to standard error.
            </P>
            <P>
              <strong className="text-foreground">Sports</strong> (<Src file="SportsService.swift" />,{" "}
              <Src file="SportsModels.swift" />) shows live scores from ESPN&apos;s public scoreboard for the teams chosen in
              Settings → Features → Sports. ESPN&apos;s JSON is unofficial and untrusted: it is parsed defensively, every
              string is cleaned and length-limited, and it is only ever displayed, never acted on. The service is idle
              until a team is followed, then <C>SportsPlan</C> decides what to ask next: the schedule of followed leagues
              every few hours (and on wake), one timer for the next start time, and a check about every 45 seconds only
              while a followed game is live. Everything stops when the game is final and while the display sleeps; requests
              and parsing run off the main thread, and results publish only when something changed. The live activity
              is one line (<C>BOS 3 – 2 NYR · 2nd 12:41</C>) and a short pop-up appears when a followed team scores.
            </P>

            <P>
              <strong className="text-foreground">Battery reminders</strong> (<Src file="BatteryReminders.swift" />):{" "}
              <C>BatteryMonitor</C> listens to IOKit power-source notifications (no polling) and only reports real changes.
              <C>BatteryReminderState</C> is the pure rule: on battery, one orange toast at 20% and one red toast at 10%,
              each once per discharge, reset by plugging in. Opening Notchy already below a level reminds once. Clicking
              the toast runs <C>LowPowerMode.enable</C>: macOS only lets administrators change Low Power Mode, so Notchy
              shows the standard password prompt for a fixed <C>pmset</C> command, and falls back to System Settings →
              Battery if it&apos;s cancelled or fails. If Low Power Mode is already on, the toast says so and a click just
              dismisses it. The prompt isn&apos;t a privacy permission, so it isn&apos;t in <C>Permissions.swift</C>.
              The setting (<C>batteryReminders</C>, on by default) is <strong className="text-foreground">Settings → Features → Battery → Battery reminders</strong> and is hidden on Macs without a battery.
            </P>

            <H2 id="ai">AI engines</H2>
            <P>
              The AI tab (<Src file="AssistantTab.swift" />) shows one conversation. <Src file="AssistantService.swift" /> owns
              it and hands each question to one of four engines behind a common <C>ChatEngine</C> protocol in{" "}
              <Src file="ChatEngines.swift" />. Each engine streams progress (text so far, what it&apos;s doing, sources,
              pending approvals) and returns an answer or an error.
            </P>
            <Table
              head={["Engine", "How it works", "Cost & privacy"]}
              rows={[
                [<strong key="a" className="text-foreground">On-device</strong>, <>Apple&apos;s Foundation Models framework (<C>LanguageModelSession</C>, streamed). Short text files are pasted into the prompt; the model&apos;s context is about 4,000 tokens. The session is pre-warmed when the tab opens.</>, "Free. Runs entirely on the Mac, works offline."],
                [<strong key="d" className="text-foreground">Claude Code</strong>, <>The user&apos;s own <C>claude</C> command, for quick questions without T3 Code. Notchy runs it with <C>Process</C> (argument array, no shell), the question on stdin, <C>--output-format stream-json</C>, every tool off, no MCP servers, nothing persisted, one turn, in an empty folder. Details below.</>, "Billed to whatever the user signed in to Claude Code with (usually a Claude plan). Notchy never touches its sign-in and offers no login."],
                [<strong key="b" className="text-foreground">Claude via T3 Code</strong>, <>Each chat is a T3 Code thread in a dedicated &ldquo;Notchy&rdquo; project, run by the Claude Code that T3 Code hosts. Replies are read from T3 Code&apos;s local database while Claude works. Details below.</>, "Uses the user's own Claude plan. Notchy never sees Claude credentials."],
                [<strong key="c" className="text-foreground">Claude API</strong>, <>The Messages API over HTTPS with server-sent events: web search (<C>web_search_20260209</C>) with cited sources, attachments as image/document blocks, prompt caching, server-side refusal fallbacks, and resuming <C>pause_turn</C> after long searches.</>, "Pay per use on the user's Anthropic account (API key or ant CLI sign-in)."],
              ]}
            />

            <H3>Picking an engine</H3>
            <P>
              In <strong className="text-foreground">Automatic</strong> mode (<C>EngineRouter</C>), short questions without
              files go to the on-device model; long questions and &ldquo;Ask Claude instead&rdquo; go to Claude (Claude Code first,
              then T3 Code, then the API). Files go to T3 Code or the API (with neither set up, the on-device model reads short text files): Claude Code has no way to open them, and pinning it
              for a question with files is an error rather than a silent switch. A chat keeps its engine for follow-ups. When a different engine joins mid-chat, it gets
              a short transcript of the conversation so far. Users can also pin one engine in Settings.
            </P>

            <H3>Claude Code, step by step</H3>
            <Flow
              steps={[
                "Detection (ClaudeCodeCLI.detect) checks ~/.local/bin/claude, ~/.claude/local/claude, /opt/homebrew/bin/claude, /usr/local/bin/claude, then absolute PATH entries: it must be executable and answer claude --version with “Claude Code”. No shell is involved; the result is cached.",
                "It's looked for once at launch (on its own, so it never delays the other engines, and never while the switch is off), again when Settings → Connections opens, and after a failed answer, never on a timer. The --version check has a hard 5 second limit. Settings → Connections → AI shows Found or Not installed and the switch “Use Claude Code for Claude questions” (on by default). If it fails because it's signed out, won't start, is too old or is blocked by an administrator-managed MCP setup (it refuses --strict-mcp-config; Notchy explains that and doesn't retry without it), Automatic stops choosing it until the next good answer or Refresh, and that same question goes to the next engine with a note saying how to fix Claude Code (sign-in isn't checked before a question, so the first signed-out question is the one that finds out). If no other engine is set up, the error is shown.",
                "Each question starts claude -p --output-format stream-json --verbose --include-partial-messages with --tools \"\", --permission-mode dontAsk, --strict-mcp-config and an empty --mcp-config, --no-session-persistence, --setting-sources \"\" and --settings {\"disableAllHooks\":true} (the user's and the project's settings and hooks aren't loaded; organization-managed hooks are set by an admin and still apply), --max-turns 1 and a fixed system prompt. ANTHROPIC_API_KEY, ANTHROPIC_AUTH_TOKEN, CLAUDE_CODE_USE_BEDROCK, CLAUDE_CODE_USE_VERTEX and CLAUDE_CODE_USE_FOUNDRY are removed from its environment, so an inherited key or cloud-provider setting can't redirect a question; the CLI uses its own sign-in and billing follows it: a Claude plan, or a Console (pay-as-you-go) account. If an older version rejects an extra guard, it's retried with only the essential ones.",
                "The question and the chat so far go in through stdin, never argv. The working folder is an empty ~/Library/Application Support/Notchy/ClaudeCode.",
                "Output is parsed line by line on a background thread (malformed lines are skipped) and published about 20 times a second, with one 100,000-character limit across everything it writes. If it ever lists a tool that could act (or an MCP tool), the run is stopped. Stop terminates the process; a 3 minute limit ends it with a message.",
                "Replies can carry NOTCHY_ACTION lines, handled exactly like Claude via T3 Code: validated, then always shown as Confirm proposals. Errors say what to do (not signed in: open Terminal and run claude once).",
              ]}
            />

            <H3>Claude via T3 Code, step by step</H3>
            <Flow
              steps={[
                "Notchy creates ~/Library/Application Support/Notchy/Chats and registers it once: t3 project add --title Notchy",
                "The first question creates a thread through T3 Code's local API (thread.create) in approval-required mode, so Claude asks before commands or file changes.",
                "The question itself, and every follow-up, is sent with t3 thread send <threadId> -",
                "Dropped files are copied into the chat's files/ folder so Claude can read them without asking.",
                "While the run works, Notchy reads its messages and turn items from T3 Code's SQLite database (read-only) a few times a second.",
                "If Claude needs an approval or asks a question, it appears in the chat and is answered through T3 Code's local API.",
              ]}
            />
            <P>
              The first message carries a short preamble telling Claude Code it&apos;s answering a chat, not doing a coding
              task. Availability comes from T3 Code&apos;s provider cache (<C>~/.t3/caches/claudeAgent.json</C>): installed,
              enabled and signed in. The chats project is hidden from Notchy&apos;s Agents tab but visible in T3 Code, which
              doubles as the chat history.
            </P>

            <H3>Why not &ldquo;Sign in with Claude&rdquo;?</H3>
            <P>
              Anthropic doesn&apos;t allow third-party apps to offer Claude.ai login or to use Free, Pro, Max or Ultra plan
              credentials on users&apos; behalf (see{" "}
              <a href="https://code.claude.com/docs/en/legal-and-compliance" target="_blank" rel="noreferrer" className="text-foreground underline decoration-white/30 underline-offset-4 hover:decoration-white">
                Anthropic&apos;s legal and compliance page
              </a>
              ). So Notchy offers the two supported routes: the user&apos;s own Claude Code (run directly or inside T3 Code), and the
              API with the user&apos;s own key or Anthropic Console sign-in.
            </P>

            <H2 id="actions">AI actions</H2>
            <P>
              <Src file="AssistantActions.swift" /> defines one list of tools that every engine shares: actions (start_timer,
              start_pomodoro, stop_timer, add_todo (with an optional priority: high, medium or low), complete_todo, create_event, set_dark_mode, set_keep_awake) and
              read-only look-ups (get_agenda, get_todos, get_weather, get_daily_brief). Claude Code and Claude via T3 Code
              get the actions only, not the look-ups. Each engine receives them in its own format:
            </P>
            <Table
              head={["Engine", "How tools are offered"]}
              rows={[
                ["On-device", <>Foundation Models <C>Tool</C>s with argument schemas built in code (<C>DynamicGenerationSchema</C>). The small model gets them only when a question looks like it needs one, which keeps ordinary answers fast; the conversation carries over via the session transcript.</>],
                ["Claude API", <>Client tools with strict JSON schemas. On <C>stop_reason: &quot;tool_use&quot;</C> Notchy runs them and sends <C>tool_result</C> blocks back in the same answer.</>],
                ["Claude Code", <>Same <C>NOTCHY_ACTION</C> lines as T3 Code. The engine&apos;s action handler always confirms, whatever the settings say.</>],
                ["Claude via T3 Code", <>Claude Code can&apos;t call Notchy directly, so it&apos;s told to add <C>NOTCHY_ACTION: {"{"}…{"}"}</C> lines to its reply, which Notchy strips out and turns into proposals.</>],
              ]}
            />
            <P>
              <C>ActionCenter</C> validates every argument (ranges, lengths, date format) before anything runs, records each
              action as a card in the chat with Undo, and turns actions into proposals with a Confirm button when the user
              asked for that, or when untrusted content is involved (see the security model below).
            </P>

            <H2 id="voice">Voice &amp; daily brief</H2>
            <P>
              <strong className="text-foreground">Voice</strong> (<Src file="VoiceService.swift" />) watches only
              modifier-key changes (<C>flagsChanged</C>) for the hold-to-talk key. After the key has been held alone for
              0.35 s (so ⌘-shortcuts never trigger it), it starts <C>SFSpeechRecognizer</C> (on-device recognition when the language supports it)
              and an <C>AVAudioEngine</C> tap, shows the words in the notch as you speak, and sends the text to the AI tab
              when you let go. Clicking the mic in the AI tab (or a Home shortcut button set to Talk to AI) starts the same
              recording, which keeps going until you click Stop &amp; Send or the mic again. The audio engine is created when you start talking and released afterwards, and a recording
              stops after 60 seconds at most. Whether a microphone exists is read from <C>AVCaptureDevice.default(for: .audio)</C> at
              launch, when the AI tab opens and on <C>AVCaptureDevice.wasConnectedNotification</C> and{" "}
              <C>wasDisconnectedNotification</C> (events, nothing at idle). With none, the mic button hides, the talk key shows
              a &quot;No microphone&quot; pop-up before any permission prompt, and the microphone and speech permissions aren&apos;t asked for.
            </P>
            <P>
              <strong className="text-foreground">The daily brief</strong> (<Src file="BriefService.swift" />) is built
              once, the first time the notch opens after 5am, from data Notchy already has: today&apos;s events, the
              weather, open to-dos, a running timer, T3 Code threads that changed since 6pm yesterday and notification
              history. Apple&apos;s on-device model writes a one-line summary from those facts (only app names and counts
              of notifications, never their text). The model gets no example topics to copy, and{" "}
              <C>BriefService.isGrounded</C> drops a summary that mentions a meeting, agent, to-do, timer, notification or
              rain the brief doesn&apos;t have; then, as without Apple Intelligence, a plain summary is used. Nothing is sent
              anywhere.
            </P>
            <P>
              <strong className="text-foreground">Mail in the brief</strong> (<Src file="MailModels.swift" />,{" "}
              <Src file="MailDigestService.swift" />) is groundwork: no mail source ships yet, so outside <C>--demo</C> nothing about mail shows or runs. A source implements{" "}
              <C>MailSource</C> (<C>recentMail(since:limit:)</C> and whether it&apos;s connected). Every field is untrusted
              and cleaned on import: control and invisible formatting characters removed, snippets cut to 300 characters,
              at most 50 messages, newest first. <C>MailDigestService</C> has no timer: it fetches only when Home opens or
              the brief is made, at most once every 10 minutes, never while no source is connected or the display sleeps,
              off the main thread, publishing only real changes. The brief shows how many unread, important emails there
              are and one line about them. <strong className="text-foreground">That line is written on-device only</strong>:{" "}
              <C>MailSummarizer.engine</C> returns Apple&apos;s model or nothing, whatever AI the person picked, and the
              model runs with no tools on the mail quoted as untrusted data; its answer is display-only, with links
              removed. Without Apple Intelligence the brief lists sender and subject instead, and never falls back to
              Claude. Mail stays out of the brief text the AI reads (<C>get_daily_brief</C>), and it&apos;s drawn verbatim
              so links are never clickable. Before a source lets mail into a chat it must call{" "}
              <C>AssistantService.markMailInChat</C>: that chat is then answered only on-device, with every action
              needing Confirm. Try it with <C>--demo --show brief-mail</C>.
            </P>

            <P>
              <strong className="text-foreground">Permissions, once.</strong> <Src file="Permissions.swift" /> checks and
              requests every permission in one place. The welcome window ends on Settings → Permissions, whose Allow all
              asks for whatever the enabled features need in a row (calendar, microphone and speech recognition for
              voice, location, Bluetooth, Apple Events for System Events, Music, Spotify and Amphetamine, and
              Accessibility, which shows Apple&apos;s prompt). Full Disk Access and Accessibility can only be switched on in System
              Settings, so each has a row button that opens its pane. Anything
              skipped is still asked the first time a feature needs it. Bluetooth is the exception: IOBluetooth waits on
              the main thread while its prompt is open, so <Src file="BluetoothService.swift" /> only starts once the
              permission is decided, and asks through CoreBluetooth (which doesn&apos;t block) when you press Allow
              Bluetooth in the tab, Settings → Permissions or Allow all.
            </P>

            <H2 id="security">Security model</H2>
            <P>The rules Notchy follows so the AI can&apos;t be steered by someone other than the user:</P>
            <UL>
              <li><strong className="text-foreground">Links only fill in.</strong> <C>notchy://ask</C> pre-fills the composer with a notice; a person presses Send. Link text is marked untrusted: it&apos;s never sent to Claude via T3 Code (it may go to Claude Code, which has no tools), and its actions need confirming.</li>
              <li><strong className="text-foreground">Untrusted content means confirm.</strong> Actions become proposals when dropped files are attached, after the Claude API has read web pages in that answer, for anything in a T3 Code or Claude Code reply, and for the rest of a chat once the AI has looked up calendar events (an invite can carry any title), the daily brief or to-dos synced from Google Tasks.</li>
              <li><strong className="text-foreground">Claude Code runs with nothing to act with.</strong> No tools, no MCP servers, an empty folder, no saved session, the question on stdin, and a stop if it reports a tool that could act. Notchy never reads or stores its sign-in.</li>
              <li><strong className="text-foreground">No full-access agents.</strong> Notchy&apos;s T3 Code chats are created in <C>approval-required</C> mode. If that isn&apos;t possible, Notchy refuses to start the chat instead of falling back to T3 Code&apos;s full-access default.</li>
              <li><strong className="text-foreground">Mail stays on the Mac (groundwork, not shipped).</strong> When a mail source ships, mail is summarized only by Apple&apos;s on-device model, never sent to Claude, never acted on, and a chat that reads it needs Confirm for every action.</li>
              <li><strong className="text-foreground">Model output is data.</strong> Tool arguments are validated; links in answers only open <C>http</C>, <C>https</C> and <C>mailto</C>.</li>
              <li><strong className="text-foreground">Least privilege for secrets.</strong> The T3 Code token has only <C>orchestration:read</C> and <C>orchestration:operate</C>, expires after 30 days, is only sent to loopback addresses, and is revocable. Keys live in the keychain.</li>
              <li><strong className="text-foreground">No shells for input.</strong> Commands run with argument arrays and stdin, SQLite queries bind parameters, and file copies use only the last path component. The one exception is a fixed string: <C>LowPowerMode.script</C> asks macOS for administrator rights to run <C>/usr/bin/pmset -a lowpowermode 1</C> (the standard password prompt). Nothing typed, read or generated is ever part of it.</li>
            </UL>

            <H2 id="t3">T3 Code integration</H2>
            <P>
              The Agents tab (<Src file="AgentsService.swift" />) lists, prompts and starts T3 Code agents with T3 Code&apos;s
              own CLI, and reads status from its database so it can react instantly without polling the CLI.
            </P>
            <Table
              head={["Need", "How"]}
              rows={[
                ["Projects & threads", <><C>t3 thread list --json --project</C>, plus project folders from <C>projection_projects</C></>],
                ["Sub-agents", <>The CLI doesn&apos;t list them, so the status query also reads each thread&apos;s <C>$.lineage</C> (<C>relationshipToParent = &apos;subagent&apos;</C>, parent and root ids). Ones that ran (or are waiting on you), aren&apos;t archived and whose parent is shown appear under the parent&apos;s project. They announce needing you (also when they first appear already waiting) but not finishing, leave the morning brief&apos;s finished and failed counts, have no message box (only typed answers to their questions), and disappear between CLI reads once the database drops them. Helpers that never ran don&apos;t trigger a CLI read. If those columns change, Notchy reads status alone and skips them</>],
                ["Status (cheap, every few seconds)", <>The latest run&apos;s status and pending requests from <C>orchestration_v2_projection_runs</C> and <C>…_runtime_requests</C>, only when the database&apos;s files have changed</>],
                ["Messages", <><C>t3 thread show &lt;id&gt; --json --messages 6</C>, only when that thread&apos;s messages changed</>],
                ["Send / start", <><C>t3 thread send</C> and <C>t3 thread start</C>; a busy agent gets the message as its next turn</>],
                ["Approval & question details", <><C>approval_request</C> and <C>user_input_request</C> turn items for pending runtime requests</>],
                ["Answering them", "T3 Code's local server API (below), because the CLI can't respond to requests"],
              ]}
            />
            <H3>Answering approvals and questions</H3>
            <P>
              <Src file="T3Remote.swift" /> does what T3 Code&apos;s own remote clients do, entirely on the user&apos;s Mac:
            </P>
            <Flow
              steps={[
                "Ask the CLI for a scoped token once: t3 auth session issue --scope orchestration:read --scope orchestration:operate --label Notchy",
                "Keep it in the keychain. The user can revoke it with Disconnect in Settings → Connections → T3 Code agents (t3 auth session revoke).",
                "Read the server's address from ~/.t3/userdata/server-runtime.json (e.g. http://127.0.0.1:3773).",
                "Exchange the token for a one-time ticket: POST /api/auth/websocket-ticket/rpc",
                "Open ws://127.0.0.1:3773/ws?orchestrationProtocol=2&wsTicket=… and send one orchestration.dispatchCommand request.",
                "The command is runtime-request.respond with a decision (accept, acceptForSession, decline) or answers keyed by question id.",
              ]}
            />
            <Pre>{`{ "_tag": "Request", "id": "1", "tag": "orchestration.dispatchCommand", "headers": [],
  "payload": { "type": "runtime-request.respond", "commandId": "<uuid>",
               "threadId": "<thread>", "requestId": "<request>",
               "decision": "accept" } }          // or "answers": { "<question id>": "Label" }`}</Pre>
            <P>
              Single-choice answers are a string and multi-choice answers an array of labels. These are T3 Code internals,
              not a published API, so Notchy falls back gracefully (&ldquo;Review in T3 Code&rdquo;) if a T3 Code update changes them.
            </P>

            <H2 id="connections">Connections</H2>
            <P>Everything Notchy talks to, and when. Nothing is contacted unless the feature that needs it is turned on.</P>
            <Table
              head={["Connection", "Used for", "What's sent"]}
              rows={[
                ["Apple Foundation Models (on-device)", "Quick AI answers, AI actions, the brief's summary", "Nothing leaves the Mac"],
                ["Speech framework & microphone", "Voice (while the talk key is held, or after you click the mic until you stop it, 60 s at most)", "On-device recognition where supported"],
                ["claude (the user's Claude Code, run locally)", "Claude Code engine", "The question and the chat so far go to the app on stdin; it talks to Anthropic through the user's own Claude Code sign-in (a cloud-provider setting in Notchy's environment is removed first, so it doesn't go to Bedrock, Vertex or Foundry). Notchy sends nothing itself"],
                ["T3 Code CLI, database & local server (127.0.0.1)", "Agents tab, approvals, Claude chats", "Stays on the Mac; Claude Code inside T3 Code then talks to Anthropic on the user's plan"],
                ["api.anthropic.com", "Claude API engine", "The question, the chat so far, attached files and the results of look-ups it asks for (agenda, to-dos, weather, the daily brief), with the user's key or ant CLI sign-in"],
                ["api.open-meteo.com (and its geocoding API)", "Weather: the Weather tab, or a Weather tile on Home (even with the tab off)", "Your location's coordinates (rounded), or the city you pick in Settings instead. Settings → Permissions → Location says so"],
                ["site.api.espn.com", "Sports: scores once you follow a team; team lists when you open Settings → Features → Sports → Choose teams…", "The league and day being asked about; nothing about you. Schedules every few hours, a check at each start time, and about every 45 s only while a followed game is live"],
                ["lrclib.net", "Lyrics", "Song title, artist, album and duration"],
                ["api.github.com / github.com", "Update checks (at launch, then every 12 hours, unless turned off in Settings → About) and downloads", "Nothing personal; the app's version in the User-Agent"],
                ["Spotify's image servers", "Album art while Spotify plays", "The artwork address Spotify gives; nothing about you"],
                ["Spotify, Music, System Events, Amphetamine (AppleScript)", "Media controls, Dark Mode, Keep Awake", "Local Apple Events"],
                ["EventKit, CoreAudio, IOKit, IOBluetooth, DisplayServices", "Calendar, volume, battery, Bluetooth, brightness", "Local system frameworks"],
                ["Notification Center's database (read-only)", "Notification previews & history", "Local; needs Full Disk Access"],
              ]}
            />

            <H2 id="storage">What&apos;s stored where</H2>
            <Table
              head={["Item", "Where"]}
              rows={[
                ["Claude API key", <>Keychain, service <C>dev.notchisland.app</C>, account <C>claude-api-key</C></>],
                ["T3 Code access token", <>Keychain, account <C>t3-session</C> (revocable)</>],
                ["Settings, tabs, notch size, look (Black or Liquid Glass) and what shows at each size, AI engine choice, models, action/voice/brief settings", "UserDefaults (dev.notchisland.app)"],
                ["Claude Code answers", "Not saved by Notchy (the app is run with --no-session-persistence); the chat so far is kept in memory only, in an empty folder under ~/Library/Application Support/Notchy/ClaudeCode"],
                ["Claude chats via T3 Code", "Threads in T3 Code's \"Notchy\" project; attachments under ~/Library/Application Support/Notchy/Chats/files"],
                ["On-device and API chats", "In memory only, cleared on New chat or quit"],
                ["To-dos and the file shelf (file paths only)", "UserDefaults on the Mac"],
                ["Screen Time tallies", "~/Library/Application Support/NotchIsland/screentime.json (on the Mac only)"],
              ]}
            />

            <H2 id="automation">URL automation</H2>
            <P>Handy from Shortcuts, Raycast or a terminal:</P>
            <Pre>{`open "notchy://ask?q=What%27s%20a%20good%20name%20for%20a%20cat"   # fill in a question (you press Send)
open "notchy://open?tab=claude"     # open a tab (home, claude, calendar, timer, weather, sports, agents, shelf, …)
open "notchy://timer?minutes=10"
open "notchy://pomodoro"
open "notchy://settings?page=connections"   # tabs, home, size, features, connections, permissions, developer, about
open "notchy://collapse"            # close the island
open "notchy://update"              # check for an update (opens Settings → About; only signed updates install)`}</Pre>

            <H2 id="build">Build, test &amp; release</H2>
            <Pre>{`git clone ${repo}.git && cd notchy
./build.sh            # build build/Notchy.app
./build.sh install    # build, copy to /Applications, launch
./scripts/test.sh     # unit tests (offline, about 20–30 s)
./scripts/motion-check.sh   # on-screen motion check (before releases; needs ffmpeg + Screen Recording)`}</Pre>
            <P>
              Both scripts check that the SDK can compile SwiftUI&apos;s <C>@State</C>. The macOS 27.3 SDK needs a macro
              plugin that only Xcode includes, so with just the Command Line Tools they use the newest installed SDK that
              works and print its name. Those builds use Notchy&apos;s own island layout instead of Live Activities.
            </P>
            <P>
              The test suite (Swift Testing) covers the Claude request builder and stream parser (text, thinking, web search,
              citations, paused turns, refusals, fallbacks), attachments, engine routing, the on-device prompt, the whole
              API conversation against a mocked server, the Claude Code engine against a fake <C>claude</C> script (arguments, stdin, stream parsing, cancel and timeout, actions as proposals), and the T3 Code chat engine end to end against a fake <C>t3</C>{" "}
              command and a scratch copy of T3 Code&apos;s database. A regression net sweeps every demo state, tab, notch size, look
              and screen through every step of the island&apos;s spring (the window always holds the island and never much
              more, the top edge stays pinned), plus keyboard focus on every tab, idle timers and one-line live activities;
              every bug fix adds a test named for its symptom. <C>./scripts/motion-check.sh</C> plays the demo on screen,
              records only a strip around the island and flags frames where the island drops, jumps or blinks. Live tests against
              real services are opt-in:
            </P>
            <Pre>{`NOTCHY_LIVE_ONDEVICE=1 ./scripts/test.sh --filter Live     # Apple's model on this Mac
NOTCHY_LIVE_T3_CHAT=1 ./scripts/test.sh --filter Live      # a real chat through T3 Code (your Claude plan)
NOTCHY_LIVE_T3=1 ./scripts/test.sh --filter Live           # round trip to T3 Code's local API
NOTCHY_LIVE_CLAUDE_CLI=1 ./scripts/test.sh --filter Live   # your real claude app (a few tokens of your plan)
NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh --filter Live   # Claude API (a few cents)
NOTCHY_LIVE_SPORTS=1 ./scripts/test.sh --filter Live       # ESPN's real scoreboards (no account)`}</Pre>
            <P>
              <C>--demo</C> launches with sample data and never saves anything; <C>./website/scripts/make-clips.sh</C>{" "}
              uses it to render the website&apos;s feature clips (see <C>website/WEBSITE.md</C>). Releases are DMG and ZIP files on GitHub Releases; the in-app updater
              downloads the ZIP and only installs it if it&apos;s signed with the same certificate as the running app
              and runs on this Mac&apos;s macOS. The release workflow adds a hidden{" "}
              <C>{"<!-- notchy-minimum-macos: 14.0 -->"}</C> line (from <C>LSMinimumSystemVersion</C>) to the notes, so a
              version that needs a newer macOS is never offered; the downloaded app&apos;s own <C>Info.plist</C> is
              checked again before installing.
            </P>
            <P>
              <strong>Developer mode</strong> (Settings → Developer) is a password-protected members area for early
              testers: install any earlier version (automatic updates pause so it stays) and get betas. A beta is a
              release with <C>NotchyBeta</C> set to true in <C>Info.plist</C>; it&apos;s published as a GitHub
              pre-release, which the regular updater never offers. The password is checked
              against a salted PBKDF2 hash in <C>DeveloperMode.swift</C> (change it with{" "}
              <C>scripts/developer-password.sh</C>). It keeps the area out of the way and isn&apos;t a security boundary:
              every install still has to be signed like the running app.
            </P>

            <H2 id="contribute">Extending Notchy</H2>
            <UL>
              <li>
                <strong className="text-foreground">A new tab:</strong> add a case to <C>NotchTab</C> in{" "}
                <Src file="Features.swift" />, a service if it needs one (start/stop it in{" "}
                <C>applyFeatureState</C>), and a view in the tab switch in <Src file="ExpandedViews.swift" />. Tab
                content only scrolls up and down, because two-finger sideways swipes over the island switch tabs (see{" "}
                <C>TabSwipe</C> in <Src file="TrackpadGestures.swift" />): content never scrolls sideways with a sideways
                swipe. For a row of cards use <C>SideScroller</C> (<Src file="SideScroller.swift" />), which moves with
                up/down scrolling. Let chips and pills wrap with <C>WrapStack</C> and cap content that can grow with{" "}
                <C>ScrollsWhenTall</C> (both in <Src file="WrapStack.swift" />).
              </li>
              <li>
                <strong className="text-foreground">A new AI engine</strong> (Ollama, another provider…): implement{" "}
                <C>ChatEngine</C> (<C>ask</C> streams <C>EngineUpdate</C>s and returns an <C>EngineResult</C>; <C>reset</C>{" "}
                forgets the chat), add a <C>ChatEngineKind</C>, report availability in{" "}
                <C>AssistantService.refreshAvailability</C>, and decide where <C>EngineRouter</C> should send questions.
              </li>
              <li>
                <strong className="text-foreground">A new drop action:</strong> add a case to <C>DropAction</C> and handle it in{" "}
                <C>NotchViewModel.run(_:on:)</C>.
              </li>
            </UL>
            <P>
              Issues and pull requests are welcome on{" "}
              <a href={repo} target="_blank" rel="noreferrer" className="text-foreground underline decoration-white/30 underline-offset-4 hover:decoration-white">GitHub</a>.
              When reporting a bug, right-click the island → <strong className="text-foreground">Copy diagnostics</strong>{" "}
              for an anonymous report.
            </P>
          </article>
        </div>
      </main>
      <Footer />
    </>
  );
}
