"use client";

import React from "react";
import Link from "next/link";
import {
  Sparkles,
  Wand2,
  MessageCircle,
  Paintbrush,
  Code2,
  BookOpen,
  Languages,
  HelpCircle,
  Star,
} from "lucide-react";
import { motion } from "framer-motion";

export default function MagicToolsScreen() {
  const tools = [
    {
      title: "AI Chat",
      subtitle: "Talk to Nimmy, your magical wizard companion.",
      icon: "💬",
      color: "border-magical-purple/30 text-magical-purple",
      route: "/chat",
    },
    {
      title: "Image Generator",
      subtitle: "Create visual magic with your words.",
      icon: "🎨",
      color: "border-lavender/30 text-lavender",
      route: "/tools/image-generator",
    },
    {
      title: "Content Writer",
      subtitle: "Write stories, emails, and more with magic.",
      icon: "✍️",
      color: "border-golden-accent/30 text-golden-accent",
      route: "/tools/content-writer",
    },
    {
      title: "Code Helper",
      desc: "Code like a wizard with AI assistance.",
      icon: "💻",
      color: "border-soft-pink/30 text-soft-pink",
      route: "/tools/code-helper",
    },
    {
      title: "Study Buddy",
      subtitle: "Learn anything faster with Nimmy.",
      icon: "📚",
      color: "border-lavender/30 text-lavender",
      route: "/tools/study-buddy",
    },
    {
      title: "Translator",
      subtitle: "Speak every language with Nimmy.",
      icon: "🌐",
      color: "border-magical-purple/30 text-magical-purple",
      route: "/tools/translator",
    },
    {
      title: "Story Generator",
      subtitle: "Weave magical tales together.",
      icon: "📖",
      color: "border-golden-accent/30 text-golden-accent",
      route: "/tools/story-generator",
    },
    {
      title: "Summarizer",
      subtitle: "Condense long text into magic.",
      icon: "📋",
      color: "border-soft-pink/30 text-soft-pink",
      route: "/tools/summarizer",
    },
  ];

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <Link href="/" className="fixed top-4 left-4 z-50">
        <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all">
          ← Back to Home
        </button>
      </Link>

      <div className="flex-1 max-w-7xl mx-auto w-full p-4 sm:p-6 lg:p-8">
        {/* Header */}
        <div className="mb-8 flex flex-col items-center text-center">
          <div className="w-16 h-16 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-4">
            <Wand2 className="w-8 h-8 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple mb-2 font-magical">
            Magic Tools
          </h1>
          <p className="text-lavender/90 text-sm">
            Every tool speaks your language. Create, learn, and discover.
          </p>
        </div>

        {/* Tool Grid */}
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
          {tools.map((tool, idx) => (
            <motion.div
              key={idx}
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ delay: idx * 0.1 }}
              className="magical-card rounded-2xl p-6 flex flex-col items-center text-center border-magical-purple/20 group hover:border-magical-purple/50"
            >
              <div className="w-16 h-16 rounded-2xl bg-cream-paper border border-magical-purple/20 flex items-center justify-center mb-6 group-hover:animate-sparkle transition-all duration-300">
                <span className="text-3xl">{tool.icon}</span>
              </div>
              <h3 className="text-lg font-bold text-midnight-purple mb-2 font-magical">
                {tool.title}
              </h3>
              <p className="text-sm text-midnight-purple/80">
                {tool.subtitle}
              </p>
            </motion.div>
          ))}
        </div>
      </div>
    </div>
  );
}
