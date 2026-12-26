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
  // Only a few small labels and the docs' code use it, so it doesn't compete with the headline for bandwidth.
  preload: false,
});

const TITLE = "Notchy — The AI notch for your Mac";

export const metadata: Metadata = {
  metadataBase: new URL(SITE.url),
  title: TITLE,
  description: SITE.description,
  applicationName: SITE.name,
  alternates: { canonical: SITE.url },
  // Paths in /public are not basePath-aware in metadata, so prefix them.
  icons: {
    // Small files for the tab and home-screen icons; the big icon.png is for link previews and the web manifest.
    icon: [
      { url: asset("/icon-32.png"), type: "image/png", sizes: "32x32" },
      { url: asset("/icon-192.png"), type: "image/png", sizes: "192x192" },
    ],
    apple: [{ url: asset("/apple-icon-180.png"), sizes: "180x180" }],
  },
  manifest: asset("/manifest.webmanifest"),
  keywords: [
    "MacBook notch",
    "Dynamic Island for Mac",
    "AI notch",
    "Claude",
    "macOS",
    "now playing",
    "free",
    "open source",
  ],
  openGraph: {
    type: "website",
    url: SITE.url,
    siteName: SITE.name,
    locale: "en_US",
    title: TITLE,
    description: SITE.description,
    images: [{ url: SITE.shareImage, width: 1200, height: 630, alt: SITE.shareImageAlt }],
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: SITE.description,
    images: [{ url: SITE.shareImage, alt: SITE.shareImageAlt }],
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
