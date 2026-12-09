import type { Metadata, Viewport } from "next";
import "./globals.css";
import HydroAssistantBubble from "@/components/HydroAssistantBubble";

export const viewport: Viewport = {
  themeColor: "#060a14",
  width: "device-width",
  initialScale: 1,
};

export const metadata: Metadata = {
  title: "Jadugar Nimmy AI — Magic Begins With Nimmy!",
  description:
    "Jadugar Nimmy AI is your cute wizard companion for voice-first AI conversations, magical AI tools, and creative creation. Chat, generate images, write content, code, study, translate, and more — all with Nimmy's magical charm.",
  keywords: [
    "Jadugar Nimmy AI",
    "Nimmy AI",
    "AI Assistant",
    "Voice AI",
    "Magical AI",
    "AI Chat",
    "AI Tools",
    "Personal AI",
    "Wizard AI",
  ],
  authors: [{ name: "Jadugar Nimmy AI" }],
  openGraph: {
    title: "Jadugar Nimmy AI — Magic Begins With Nimmy!",
    description: "Your cute wizard companion for voice-first AI conversations and magical tools.",
    type: "website",
    locale: "en_IN",
    siteName: "Jadugar Nimmy AI",
  },
  twitter: {
    card: "summary_large_image",
    title: "Jadugar Nimmy AI — Magic Begins With Nimmy!",
    description: "Your cute wizard companion for voice-first AI conversations.",
    creator: "@jadugarnimmy",
  },
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en" className="dark">
      <body className="min-h-screen bg-midnight-purple text-cream-paper font-sans antialiased selection:bg-magical-purple selection:text-soft-white">
        {children}
        <HydroAssistantBubble />
      </body>
    </html>
  );
}
