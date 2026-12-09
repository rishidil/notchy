import type { Metadata } from "next";
import { Footer } from "@/components/site/footer";
import { Nav } from "@/components/site/nav";
import { SITE } from "@/lib/site";

export const metadata: Metadata = {
  title: "Developer docs — Notchy",
  description:
    "How Notchy works: the app's architecture, its AI engines (Apple on-device, Claude Code, Claude via T3 Code, Claude API), the T3 Code integration, every network connection, and how to build and test it.",
};

const repo = SITE.githubUrl;
const src = (file: string) => `${repo}/blob/main/Sources/NotchIsland/${file}`;

const toc = [
  { id: "overview", label: "Overview" },
  { id: "architecture", label: "Architecture" },
  { id: "ai", label: "AI engines" },
  { id: "actions", label: "AI actions" },
  { id: "voice", label: "Voice & daily brief" },
  { id: "google-tasks", label: "Google Tasks sync" },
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
    <h2 id={id} className="scroll-mt-24 border-t border-white/[0.06] pt-10 text-2xl font-semibold tracking-tight first:border-0 first:pt-0">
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
  return <code className="rounded bg-white/10 px-1.5 py-0.5 font-mono text-[0.85em] text-foreground">{children}</code>;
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
    <a href={src(file)} target="_blank" rel="noreferrer" className="font-mono text-[0.85em] text-foreground underline-offset-4 hover:underline">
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
          <span>{s}</span>
        </li>
      ))}
    </ol>
  );
}

export default function DocsPage() {
  return (
    <>
      <Nav />
      <main className="mx-auto w-full max-w-6xl flex-1 px-4 py-14 sm:px-6 sm:py-20">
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
            </P>
            <UL>
              <li>Requires Apple silicon and macOS 14+. The on-device AI engine needs macOS 26 with Apple Intelligence.</li>
              <li>Each feature only starts the services it needs, and only asks for permissions when you turn it on.</li>
              <li>
                On MacBook Pros with Apple&apos;s Dynamic Island (PROLED XDR, <C>Mac17,10</C>–<C>Mac17,13</C>), Notchy builds
                around it: the tabs sit beside Apple&apos;s island in the top band (in their own row only when they don&apos;t
                fit there), live activities sit on either side of it, and music, volume and brightness are left to Apple.
                The open island hugs its content (Home is one column, measured with a <C>PreferenceKey</C>, and as narrow
                as the tabs and Apple&apos;s island allow). When Apple&apos;s island grows, everything slides down to start
                8 pt below it and moves back when it shrinks. There&apos;s no public API for the island, so its frame
                (width and bottom edge) is read from the window list when Notchy opens, every 0.4 s while it stays
                open (stopped on collapse and while the display sleeps), and when something changes what Apple shows,
                never while idle (<Src file="DynamicIsland.swift" />). To try it on any Mac: <C>defaults write
                dev.notchisland.app simulateDynamicIsland -bool YES</C> draws a stand-in for Apple&apos;s island, and{" "}
                <C>simulateDynamicIslandExpanded -bool YES</C> makes it 330×190 pt like an open Now Playing; both go through
                the same measuring path, so <C>--demo --snapshots</C> shows the slide-below layout.
              </li>
              <li>Background work is coalesced and pauses while the display sleeps; an efficiency mode halves it if CPU use climbs.</li>
            </UL>

            <H2 id="architecture">Architecture</H2>
            <P>Three layers, all on the main thread except for I/O, which runs on background queues and hops back:</P>
            <Table
              head={["Layer", "What it does", "Key files"]}
              rows={[
                ["Window", "A borderless, non-activating panel above the menu bar. Samples the pointer on a light timer (not every mouse event), passes clicks through outside the island, detects file drags.", <Src key="w" file="NotchWindowController.swift" />],
                ["View model", "One ObservableObject: expanded/collapsed state, which live activity wins, tabs, sizes, drop actions, URL commands. Merges every service's changes into one publisher.", <Src key="v" file="NotchViewModel.swift" />],
                ["Views", "The notch shape, collapsed live activities, the expanded tabs and Settings.", <span key="s"><Src file="NotchViews.swift" />, <Src file="ExpandedViews.swift" />, <Src file="HomeShortcut.swift" /> (the Home button; set in Settings → Features → Home → Shortcut button), <Src file="FeatureTabs.swift" />, <Src file="AssistantTab.swift" />, <Src file="SettingsView.swift" /></span>],
                ["Services", "One class per feature (music, calendar, weather, timers, Bluetooth, agents, AI…), each an ObservableObject started and stopped by the view model.", <span key="x"><Src file="AssistantService.swift" />, <Src file="AgentsService.swift" />, <Src file="MusicController.swift" />, …</span>],
              ]}
            />
            <P>
              <strong className="text-foreground">Live activities</strong> are picked by priority in{" "}
              <C>NotchViewModel.activity</C>: short-lived pop-ups (HUD, notifications, toasts) first, then a running timer,
              an agent waiting for you, the AI working on an answer you aren&apos;t looking at, running agents, a live game of a team
              you follow, music, and an upcoming meeting. Agents are compact by default (<C>agentsCompact</C>, Settings → Features → Keep agents
              small while they work): a dot beside the notch at its normal height, green while working and orange when
              one needs you, with the needs-you moment shown as a pop-up. Opening the island while one needs you goes
              straight to its request on the Agents tab. With the setting off, agents show a line under the notch.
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
              The setting (<C>batteryReminders</C>, on by default) is <strong className="text-foreground">Settings → Features → Battery reminders</strong> and is hidden on Macs without a battery.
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
              then T3 Code, then the API). Files go to T3 Code or the API: Claude Code has no way to open them, and pinning it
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
              read-only look-ups (get_agenda, get_todos, get_weather, get_daily_brief). Each engine receives them in its
              own format:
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
              when you let go. The audio engine is created when you start talking and released afterwards, and a recording
              stops after 60 seconds at most.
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
              <strong className="text-foreground">Permissions, once.</strong> <Src file="Permissions.swift" /> checks and
              requests every permission in one place. The welcome window ends on Settings → Permissions, whose Allow All
              asks for whatever the enabled features need in a row (calendar, microphone and speech recognition for
              voice, location, Bluetooth, Apple Events for System Events, Music, Spotify and Amphetamine, and
              Accessibility). Full Disk Access can only be granted in System Settings, so that pane is opened. Anything
              skipped is still asked the first time a feature needs it.
            </P>

            <H2 id="google-tasks">Google Tasks sync</H2>
            <P>
              Optional, and hidden until the app has a Google client ID. <Src file="GoogleAuth.swift" /> signs in
              (OAuth 2.0 for installed apps: PKCE, a one-shot listener on <C>http://127.0.0.1:&lt;random port&gt;</C>, the
              default browser, the <C>state</C> checked, only the <C>https://www.googleapis.com/auth/tasks</C> scope) and
              keeps the tokens in the keychain. <Src file="GoogleTasks.swift" /> is the REST client and the merge, and{" "}
              <Src file="GoogleTasksSync.swift" /> decides when to sync: when the To-Do tab opens, a few seconds after a
              change, after the Mac wakes, and every 15 minutes (a coalesced <C>Timer.every</C> that skips ticks while the
              display sleeps). None of it runs unless someone is signed in.
            </P>
            <UL>
              <li><strong className="text-foreground">What syncs.</strong> Title, done, due day and notes, both ways, plus deletions. Priority stays on the Mac. The person picks one task list (the first one, &ldquo;My Tasks&rdquo;, by default).</li>
              <li><strong className="text-foreground">Conflicts.</strong> Each to-do remembers how it looked at the last sync, so a side that didn&apos;t change simply follows the other. If both changed, the later edit wins (the to-do&apos;s <C>updated</C> against Google&apos;s). A deletion wins over an edit, except that an edit made on the Mac is added to Google again if the task was deleted there. The first time, to-dos and tasks with the same title are matched instead of duplicated.</li>
              <li><strong className="text-foreground">Untrusted text.</strong> Tasks in a Google list aren&apos;t always typed by the person: Google adds some by itself, and other apps can write tasks through the same API. (Tasks assigned to you from Docs or Chat aren&apos;t part of the list request, so they don&apos;t sync.) To-dos from Google are marked, and once the AI has read them (<C>get_todos</C>, the brief) every action in that chat needs confirming.</li>
              <li><strong className="text-foreground">Errors.</strong> A 401 refreshes the token and retries once; offline, rate limits (429, <C>Retry-After</C>) and server errors show a plain message and back off (2 minutes, doubling, up to 15). A sign-in Google has revoked returns to Connect.</li>
              <li><strong className="text-foreground">Disconnect</strong> deletes the token from the keychain right away, finishes any deletions still owed to Google, and tells Google to revoke the token (best effort, in the request body, never the address: if the Mac is offline Google isn&apos;t told, and the person can remove Notchy at myaccount.google.com/permissions). The to-dos are unlinked and nothing else is deleted on either side.</li>
            </UL>
            <H3>Setting up the Google client (maintainers)</H3>
            <P>
              The app ships with <C>GoogleClientID</C> and <C>GoogleClientSecret</C> empty in <C>Resources/Info.plist</C>.
              For a Desktop app Google treats the &ldquo;secret&rdquo; as public, so both end up inside the app. Create them once:
            </P>
            <ol className="mt-4 list-decimal space-y-2 pl-5 leading-relaxed text-muted-foreground marker:text-white/30">
              <li>Open <C>console.cloud.google.com</C>, click the project picker at the top, then <strong className="text-foreground">New project</strong>. Name it &ldquo;Notchy&rdquo; and create it.</li>
              <li><strong className="text-foreground">APIs &amp; Services → Library</strong>, search &ldquo;Google Tasks API&rdquo;, open it and click <strong className="text-foreground">Enable</strong>.</li>
              <li><strong className="text-foreground">APIs &amp; Services → OAuth consent screen</strong> (called Google Auth platform in newer consoles). Choose <strong className="text-foreground">External</strong>, enter the app name &ldquo;Notchy&rdquo;, a support email and a developer contact email. Under <strong className="text-foreground">Data Access</strong> (Scopes) add <C>https://www.googleapis.com/auth/tasks</C>. Under <strong className="text-foreground">Audience</strong> (Test users) add every Google account that should try it. Leave the publishing status on <strong className="text-foreground">Testing</strong> to start.</li>
              <li><strong className="text-foreground">APIs &amp; Services → Credentials → Create credentials → OAuth client ID</strong>. Application type <strong className="text-foreground">Desktop app</strong>, name &ldquo;Notchy&rdquo;, <strong className="text-foreground">Create</strong>. Copy the client ID (ends in <C>.apps.googleusercontent.com</C>) and the client secret. A Desktop app needs no redirect address registered: Google allows <C>http://127.0.0.1</C> on any port.</li>
              <li>Try it locally: <C>NOTCHY_GOOGLE_CLIENT_ID=… NOTCHY_GOOGLE_CLIENT_SECRET=… ./build.sh run</C>. <C>build.sh</C> writes them into the built app&apos;s Info.plist only (never the repository), and Settings → Connections shows <strong className="text-foreground">Google Tasks</strong>.</li>
              <li>Releases: in GitHub, <strong className="text-foreground">Settings → Environments → release → Environment secrets</strong>, add <C>GOOGLE_CLIENT_ID</C> and <C>GOOGLE_CLIENT_SECRET</C> (or <C>gh secret set GOOGLE_CLIENT_ID --env release</C>). <C>release.yml</C> passes them to <C>build.sh</C> for the next release. Without them the release simply hides the feature.</li>
            </ol>
            <P>
              While the consent screen is in <strong className="text-foreground">Testing</strong>, only the listed test users can sign in and Google
              makes their sign-in expire after 7 days (Notchy then asks them to connect again). To lift both, click{" "}
              <strong className="text-foreground">Publish app</strong>. The Tasks scope is a sensitive scope, so until Google verifies the app
              people see an &ldquo;unverified app&rdquo; warning (Advanced → Go to Notchy), and unverified apps are capped at 100 users.
              Verification needs a homepage, a privacy policy link and a short demo video.
            </P>

            <H2 id="security">Security model</H2>
            <P>The rules Notchy follows so the AI can&apos;t be steered by someone other than the user:</P>
            <UL>
              <li><strong className="text-foreground">Links only fill in.</strong> <C>notchy://ask</C> pre-fills the composer with a notice; a person presses Send. Link text is marked untrusted: it&apos;s never sent to Claude via T3 Code (it may go to Claude Code, which has no tools), and its actions need confirming.</li>
              <li><strong className="text-foreground">Untrusted content means confirm.</strong> Actions become proposals when dropped files are attached, after the Claude API has read web pages in that answer, and for anything in a T3 Code or Claude Code reply.</li>
              <li><strong className="text-foreground">Claude Code runs with nothing to act with.</strong> No tools, no MCP servers, an empty folder, no saved session, the question on stdin, and a stop if it reports a tool that could act. Notchy never reads or stores its sign-in.</li>
              <li><strong className="text-foreground">No full-access agents.</strong> Notchy&apos;s T3 Code chats are created in <C>approval-required</C> mode. If that isn&apos;t possible, Notchy refuses to start the chat instead of falling back to T3 Code&apos;s full-access default.</li>
              <li><strong className="text-foreground">Model output is data.</strong> Tool arguments are validated; links in answers only open <C>http</C>, <C>https</C> and <C>mailto</C>.</li>
              <li><strong className="text-foreground">Least privilege for secrets.</strong> The T3 Code token has only <C>orchestration:read</C> and <C>orchestration:operate</C>, expires after 30 days, is only sent to loopback addresses, and is revocable. Keys live in the keychain.</li>
              <li><strong className="text-foreground">Google sign-in is a loopback, PKCE flow.</strong> The one-shot listener only accepts an answer with the right <C>state</C>, tokens live in the keychain and travel only in headers and request bodies, and to-dos synced from Google count as untrusted text for the AI.</li>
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
                "Keep it in the keychain. The user can revoke it in Settings (t3 auth session revoke).",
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
              not a published API, so Notchy falls back gracefully (&ldquo;Review in T3&rdquo;) if a T3 Code update changes them.
            </P>

            <H2 id="connections">Connections</H2>
            <P>Everything Notchy talks to, and when. Nothing is contacted unless the feature that needs it is turned on.</P>
            <Table
              head={["Connection", "Used for", "What's sent"]}
              rows={[
                ["Apple Foundation Models (on-device)", "Quick AI answers, AI actions, the brief's summary", "Nothing leaves the Mac"],
                ["Speech framework & microphone", "Voice (only while the talk key is held)", "On-device recognition where supported"],
                ["claude (the user's Claude Code, run locally)", "Claude Code engine", "The question and the chat so far go to the app on stdin; it talks to Anthropic through the user's own Claude Code sign-in (a cloud-provider setting in Notchy's environment is removed first, so it doesn't go to Bedrock, Vertex or Foundry). Notchy sends nothing itself"],
                ["T3 Code CLI, database & local server (127.0.0.1)", "Agents tab, approvals, Claude chats", "Stays on the Mac; Claude Code inside T3 Code then talks to Anthropic on the user's plan"],
                ["api.anthropic.com", "Claude API engine", "The question, the chat so far and attached files, with the user's key"],
                ["api.open-meteo.com (and its geocoding API)", "Weather", "Your location's coordinates, or the city name you search for in Settings"],
                ["site.api.espn.com", "Sports: scores once you follow a team; team lists when you open Settings → Features → Sports → Choose Teams…", "The league and day being asked about; nothing about you. Schedules every few hours, a check at each start time, and about every 45 s only while a followed game is live"],
                ["lrclib.net", "Lyrics", "Song title, artist and duration"],
                ["accounts.google.com (opened in the browser), oauth2.googleapis.com", "Google Tasks sign-in, refresh and Disconnect (only when connected)", "Nothing but the sign-in itself: the one-time code, your refresh token, and the token to revoke"],
                ["tasks.googleapis.com", "Google Tasks sync (only when connected)", "To-do titles, done state, due days and notes, for the one list you picked. Never priorities"],
                ["api.github.com / github.com", "Update checks (daily) and downloads", "Nothing personal; the app's version in the User-Agent"],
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
                ["Google Tasks sign-in", <>Keychain, account <C>google-tasks-tokens</C>; deleted by Disconnect</>],
                ["Settings, tabs, AI engine choice, models, action/voice/brief settings", "UserDefaults (dev.notchisland.app)"],
                ["Claude Code answers", "Not saved by Notchy (the app is run with --no-session-persistence); the chat so far is kept in memory only, in an empty folder under ~/Library/Application Support/Notchy/ClaudeCode"],
                ["Claude chats via T3 Code", "Threads in T3 Code's \"Notchy\" project; attachments under ~/Library/Application Support/Notchy/Chats/files"],
                ["On-device and API chats", "In memory only, cleared on New Chat or quit"],
                ["To-dos (with their priority, and the link to Google Tasks if connected) and the file shelf (file paths only)", "UserDefaults on the Mac"],
                ["Screen Time tallies", "~/Library/Application Support (on the Mac only)"],
              ]}
            />

            <H2 id="automation">URL automation</H2>
            <P>Handy from Shortcuts, Raycast or a terminal:</P>
            <Pre>{`open "notchy://ask?q=What%27s%20a%20good%20name%20for%20a%20cat"   # fill in a question (you press Send)
open "notchy://open?tab=claude"     # open a tab (home, claude, calendar, timer, weather, sports, agents, shelf, …)
open "notchy://timer?minutes=10"
open "notchy://pomodoro"
open "notchy://settings?page=connections"`}</Pre>

            <H2 id="build">Build, test &amp; release</H2>
            <Pre>{`git clone ${repo}.git && cd notchy
./build.sh            # build build/Notchy.app
./build.sh install    # build, copy to /Applications, launch
./scripts/test.sh     # unit tests (offline, a few seconds)`}</Pre>
            <P>
              The test suite (Swift Testing) covers the Claude request builder and stream parser (text, thinking, web search,
              citations, paused turns, refusals, fallbacks), attachments, engine routing, the on-device prompt, the whole
              API conversation against a mocked server, the Claude Code engine against a fake <C>claude</C> script (arguments, stdin, stream parsing, cancel and timeout, actions as proposals), and the T3 Code chat engine end to end against a fake <C>t3</C>{" "}
              command and a scratch copy of T3 Code&apos;s database. Live tests against real services are opt-in:
            </P>
            <Pre>{`NOTCHY_LIVE_ONDEVICE=1 ./scripts/test.sh --filter Live     # Apple's model on this Mac
NOTCHY_LIVE_T3_CHAT=1 ./scripts/test.sh --filter Live      # a real chat through T3 Code (your Claude plan)
NOTCHY_LIVE_T3=1 ./scripts/test.sh --filter Live           # round trip to T3 Code's local API
NOTCHY_LIVE_CLAUDE_CLI=1 ./scripts/test.sh --filter Live   # your real claude app (a few tokens of your plan)
NOTCHY_LIVE_CLAUDE=1 ANTHROPIC_API_KEY=sk-ant-… ./scripts/test.sh --filter Live   # Claude API (a few cents)`}</Pre>
            <P>
              <C>--demo</C> launches with sample data and never saves anything; <C>./website/scripts/make-clips.sh</C>{" "}
              uses it to render the website&apos;s feature clips (see <C>website/WEBSITE.md</C>). Releases are DMG and ZIP files on GitHub Releases; the in-app updater
              downloads the ZIP and only installs it if it&apos;s signed with the same certificate as the running app.
            </P>
            <P>
              <strong>Developer mode</strong> (Settings → Developer) is a password-protected members area for early
              testers: install any earlier version (automatic updates pause so it stays) and get betas. A beta is a
              release with <C>NotchyBeta</C> set to true in <C>Info.plist</C>; it&apos;s published as a GitHub
              pre-release, which the regular updater (<C>/releases/latest</C>) never offers. The password is checked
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
              When reporting a bug, right-click the island → <strong className="text-foreground">Copy Diagnostics</strong>{" "}
              for an anonymous report.
            </P>
          </article>
        </div>
      </main>
      <Footer />
    </>
  );
}
