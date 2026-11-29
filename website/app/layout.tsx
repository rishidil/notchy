import type { Metadata, Viewport } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { SITE, asset } from "@/lib/site";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  metadataBase: new URL(SITE.url),
  title: "Notchy — The AI notch for your Mac",
  description: SITE.description,
  applicationName: SITE.name,
  // Paths in /public are not basePath-aware in metadata, so prefix them.
  icons: {
    // Small files for the tab icon and home-screen icon; the big icon.png is only for link previews.
    icon: [{ url: asset("/icon-128.png"), type: "image/png", sizes: "128x128" }],
    apple: [{ url: asset("/apple-icon-180.png"), sizes: "180x180" }],
  },
  keywords: [
    "MacBook notch",
    "Dynamic Island",
    "macOS",
    "menu bar",
    "now playing",
    "open source",
  ],
  openGraph: {
    type: "website",
    url: SITE.url,
    siteName: SITE.name,
    title: "Notchy — The AI notch for your Mac",
    description: SITE.description,
    images: [{ url: `${SITE.url}icon.png`, width: 512, height: 512 }],
  },
  twitter: {
    card: "summary",
    title: "Notchy",
    description: SITE.description,
    images: [`${SITE.url}icon.png`],
  },
};

export const viewport: Viewport = {
  themeColor: "#060608",
  colorScheme: "dark",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="en"
      className={`dark ${geistSans.variable} ${geistMono.variable} h-full antialiased`}
    >
      <body className="min-h-full flex flex-col overflow-x-clip">{children}</body>
    </html>
  );
}
