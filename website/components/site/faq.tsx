import {
  Accordion,
  AccordionContent,
  AccordionItem,
  AccordionTrigger,
} from "@/components/ui/accordion";
import { SectionHeading } from "@/components/site/section-heading";
import { SITE } from "@/lib/site";

const faqs: { q: string; a: React.ReactNode }[] = [
  {
    q: "Is it really free?",
    a: (
      <p>
        Yes. Notchy is free and open source under the MIT license. No account, no
        subscription, no ads. The full source is on{" "}
        <a href={SITE.githubUrl} target="_blank" rel="noreferrer">
          GitHub
        </a>
        .
      </p>
    ),
  },
  {
    q: "Is my data private?",
    a: (
      <p>
        Everything runs on your Mac. Weather comes from Open-Meteo and lyrics from LRCLIB, and
        neither needs an account. Notification content and Screen Time data never leave your Mac. Quick AI
        answers from Apple&apos;s on-device model stay on your Mac too. When a question goes to Claude, only what you
        typed and the files you dropped on Ask AI are sent to Anthropic, on your own account.
      </p>
    ),
  },
  {
    q: "Why does macOS show a security warning?",
    a: (
      <p>
        The app isn&rsquo;t notarized through Apple&rsquo;s paid developer program, so macOS
        can&rsquo;t verify who made it. The code is open for anyone to inspect, and you only need to
        click <b>Open Anyway</b> in System Settings → Privacy &amp; Security once.
      </p>
    ),
  },
  {
    q: "Does it work on Macs without a notch?",
    a: (
      <p>
        Yes — on an M1 MacBook Air, 13&Prime; MacBook Pro, iMac or external display, the island stays
        hidden until something happens (music, a timer, volume…), then appears as a slim pill at the
        top of the screen. Push your cursor to the top center to open it. Prefer something to click? Turn
        on <strong>Always show a small Notchy logo</strong> in Settings → Features for a tiny logo at the
        top of the screen.
      </p>
    ),
  },
  {
    q: "Does it work on a MacBook Pro with a Dynamic Island?",
    a: (
      <p>
        Yes. On the MacBook Pro with a PROLED XDR display, Notchy works alongside Apple&apos;s Dynamic Island instead
        of covering it. Push your cursor to the top center of the screen to open Notchy: its tabs sit in a row under
        Apple&apos;s island, and Notchy&apos;s live activities (timers, agents, AI) appear on either side of it. Apple&apos;s
        island keeps showing music, volume and brightness, so you never see them twice.
      </p>
    ),
  },
  {
    q: "Which music apps are supported?",
    a: (
      <p>
        Spotify and Apple Music, including artwork, playback controls, seeking and live lyrics.
      </p>
    ),
  },
  {
    q: "How do I connect T3 Code?",
    a: (
      <p>
        Install the T3 Code desktop app and open it once, then turn on <strong>Agents (T3 Code)</strong> in
        Notchy&apos;s Settings → Tabs. Your projects appear automatically. If one is missing, add its folder in
        Settings → Connections. When an agent needs an approval or has a question, you can answer it right in the
        notch. Notchy gets its own access token from T3 Code for that, kept in your keychain and revocable in
        Settings → Connections.
      </p>
    ),
  },
  {
    q: "Do I need to pay for the AI?",
    a: (
      <p>
        No. On a Mac with macOS 26 and Apple Intelligence, quick questions are answered by Apple&apos;s on-device model for
        free. For Claude you have two options. If you use{" "}
        <a href="https://t3.codes" target="_blank" rel="noreferrer">T3 Code</a>, Notchy runs chats through it on the
        Claude plan you already have. Or paste an Anthropic API key from{" "}
        <a href="https://platform.claude.com/settings/keys" target="_blank" rel="noreferrer">platform.claude.com</a> and
        pay Anthropic per use. Notchy never asks for your Claude password: Anthropic doesn&apos;t allow other apps to sign
        in with a Claude.ai account.
      </p>
    ),
  },
  {
    q: "Is the AI safe to let act for me?",
    a: (
      <p>
        Every action shows up in the chat with Undo, and you can switch on Ask before acting (or turn actions off) in
        Settings. Actions always ask first when outside content is involved: files you dropped, web pages, links that
        open Notchy, or replies from T3 Code. A link can only fill in a question, never send it. Claude chats through T3
        Code run in T3 Code&apos;s ask-first mode, so Claude asks before running a command or changing a file.
      </p>
    ),
  },
  {
    q: "Is voice always listening?",
    a: (
      <p>
        No. Notchy only watches for the talk key (Right ⌘ by default), never your typing, and the microphone is on only
        while you hold it. What you say is turned into text by Apple&apos;s speech recognition on your Mac.
      </p>
    ),
  },
  {
    q: "How do updates work?",
    a: (
      <p>
        From version 1.3, Notchy checks for new versions once a day and shows a pop-up in the notch when one is
        ready. Click it and Notchy updates itself in a few seconds, keeping your settings and permissions. It only
        installs updates signed by the same developer certificate. You can also check in Settings → About. Early
        testers in Settings → Developer can also go back to an earlier version or try betas.
      </p>
    ),
  },
  {
    q: "How do I switch tabs quickly?",
    a: (
      <p>
        Swipe sideways with two fingers anywhere over the open island to switch tabs. Everything inside a tab scrolls
        up and down, so sideways swipes are always for switching tabs. On Bluetooth, scroll up and down to move through
        your devices.
      </p>
    ),
  },
  {
    q: "How do I quit or change settings?",
    a: (
      <p>
        Right-click the island, or click the ⚙︎ in the expanded view and choose{" "}
        <b>Settings</b>. Turn on <b>Launch at Login</b> there so it starts with your Mac.
      </p>
    ),
  },
];

export function Faq() {
  return (
    <section id="faq" className="relative py-20 sm:py-28">
      <div className="mx-auto max-w-3xl px-4 sm:px-6">
        <SectionHeading eyebrow="FAQ" title="Questions, answered." />
        <Accordion
          type="single"
          collapsible
          defaultValue="item-0"
          className="reveal mt-12 rounded-2xl border border-white/[0.08] bg-white/[0.02] px-5 sm:px-7"
        >
          {faqs.map((f, i) => (
            <AccordionItem key={f.q} value={`item-${i}`} className="border-white/[0.07]">
              <AccordionTrigger className="py-5 text-base font-medium hover:no-underline">
                {f.q}
              </AccordionTrigger>
              <AccordionContent className="pb-5 text-[15px] leading-relaxed text-muted-foreground [&_b]:font-medium [&_b]:text-foreground">
                {f.a}
              </AccordionContent>
            </AccordionItem>
          ))}
        </Accordion>
      </div>
    </section>
  );
}
