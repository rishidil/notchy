import {
  Accordion,
  AccordionContent,
  AccordionItem,
  AccordionTrigger,
} from "@/components/ui/accordion";
import { SectionHeading } from "@/components/site/section-heading";

const faqs: { q: string; a: React.ReactNode }[] = [
  {
    q: "Is my data private?",
    a: (
      <p>
        Notchy runs on your Mac, with no account and no tracking. Weather comes from Open-Meteo, lyrics from LRCLIB and sports scores from
        ESPN, and none of them needs an account. Notification content and Screen Time data never leave your Mac. Quick AI
        answers from Apple&apos;s on-device model stay on your Mac too. When a question goes to Claude, your question
        (typed, or spoken and turned into text), the chat so far, any files you attached and anything it looks up on your
        Mac to answer (like your to-dos or calendar) are sent to Anthropic, on your own account.
      </p>
    ),
  },
  {
    q: "Does it work on my Mac?",
    a: (
      <>
        <p>
          Notchy works on any Mac with Apple silicon (M1 or newer) and macOS 14 Sonoma or later. Intel Macs aren&apos;t
          supported.
        </p>
        <ul className="list-disc space-y-2 pl-5">
          <li>
            <b>MacBook with a notch:</b> Notchy grows out of the notch.
          </li>
          <li>
            <b>Mac without a notch</b> (an M1 MacBook Air or 13&Prime; MacBook Pro, an iMac, or an external display):
            Notchy appears as a slim pill at the top center of the screen when something happens, like music, a timer
            or a volume change. Push your cursor to the top center to open it, or turn on{" "}
            <b>Always show a small Notchy logo to click</b> in Settings → Features → Notch.
          </li>
          <li>
            <b>MacBook Pro with Apple&apos;s Dynamic Island</b> (macOS 27): tap the laptop icon in the menu bar or push
            the pointer to the very top center to open Notchy. Apple&apos;s island shows music, volume, brightness and
            charging, and Notchy&apos;s live activities sit right beside it. Drag files toward the camera and the drop
            choices open before you reach it. If Notchy misses your island, choose{" "}
            <b>Settings → Features → Notch → Dynamic Island → On</b>.
          </li>
          <li>
            <b>macOS 14 Sonoma and 15 Sequoia:</b> everything works except Liquid Glass and the free answers on your
            Mac, which need macOS 26.
          </li>
        </ul>
      </>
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
        free. For Claude you have three options. If{" "}
        <a href="https://claude.com/product/claude-code" target="_blank" rel="noreferrer">Claude Code</a> is installed on
        your Mac, Notchy uses it for quick questions with the account you already signed in with, usually your Claude plan. If you use{" "}
        <a href="https://t3.codes" target="_blank" rel="noreferrer">T3 Code</a>, Notchy runs chats and files through it on
        that plan too. Or paste an Anthropic API key from{" "}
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
        Code run in T3 Code&apos;s ask-first mode, so Claude asks before running a command or changing a file. When Notchy
        uses your Claude Code it turns every tool off, so it can only answer in text.
      </p>
    ),
  },
  {
    q: "Is voice always listening?",
    a: (
      <p>
        No. Notchy only watches for the talk key (Right ⌘ by default), never your typing. The microphone turns on only
        when you ask: while you hold the key, or after you click the mic in the AI tab (or a Home shortcut button set to
        Talk to AI). After a click, it keeps listening even if the island closes: click <strong>Stop &amp; Send</strong> or the
        mic again to finish, and it also stops by itself after 60 seconds. What you say is turned into text by Apple&apos;s
        speech recognition, on your Mac for languages that support it (otherwise Apple&apos;s speech service handles it,
        as with dictation).
      </p>
    ),
  },
  {
    q: "How do updates work?",
    a: (
      <p>
        Notchy checks for new versions when it starts and twice a day, and shows a pop-up in the notch when one is
        ready. Click it and Notchy updates itself in a few seconds, keeping your settings, saved sign-ins and
        permissions. Older copies left in Applications move to the Trash. It only installs updates signed by the
        same developer certificate. You can also check, or turn off <b>Check for updates automatically</b>, in Settings → About. Early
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
        your devices. On a touchscreen Mac, tap a tab to switch, and swipe up on the island to close it (start outside any
        list, since dragging a list scrolls it).
      </p>
    ),
  },
  {
    q: "Can the notch use Liquid Glass instead of black?",
    a: (
      <p>
        Yes, on macOS 26 Tahoe or later. Choose <b>Settings → Features → Notch → Look → Liquid Glass</b>. The open
        notch and pop-ups let your wallpaper show through, and the strip around the camera stays black so the notch
        still looks like one piece. Black is the default. If <b>Reduce transparency</b> is on in System Settings →
        Accessibility → Display, the notch stays black.
      </p>
    ),
  },
  {
    q: "How do I quit or change settings?",
    a: (
      <p>
        Right-click the island, or click the ⚙︎ in the expanded view and choose{" "}
        <b>Settings</b>. Turn on <b>Launch at login</b> in Settings → Features → Notch so it starts with your Mac. While Settings is open,
        Notchy appears in the Dock with its own menus (<b>Notchy → Quit Notchy</b> quits it); when you close Settings,
        your menu bar and keyboard go straight back to the app you were using.
      </p>
    ),
  },
];

export function Faq() {
  return (
    <section id="faq" className="relative py-20 [contain-intrinsic-size:auto_1100px] [content-visibility:auto] sm:py-28">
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
