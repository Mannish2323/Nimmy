"use client";

import React, { useState, useEffect } from "react";
import Link from "next/link";
import Navbar from "@/components/Navbar";
import NimmyOrb3D, { OrbState } from "@/components/NimmyOrb3D";
import TechStackShowcase from "@/components/TechStackShowcase";
import FeatureGrid from "@/components/FeatureGrid";
import {
  Sparkles,
  ArrowRight,
  Shield,
  Zap,
  Terminal,
  Cpu,
  Layers,
  CheckCircle2,
  ExternalLink,
  Wand2,
  BookOpen,
  Wand,
  Crown,
  Users,
  CreditCard,
  HelpCircle,
  Star,
} from "lucide-react";
import { motion } from "framer-motion";
import { JadugarMascot, MagicalVoiceOrb, JadugarStatusBadge, MagicalStarsBackground, WandGlow, JadugarButton, JadugarCard } from "@/components/JadugarComponents";

export default function Home() {
  const [orbState, setOrbState] = useState<OrbState>("idle");
  const [simulatedPrompt, setSimulatedPrompt] = useState<string | null>(null);
  const [isPlaying, setIsPlaying] = useState(false);

  const samplePrompts = [
    {
      text: "Nimmy, remind me to water my plants every morning",
      state: "listening" as OrbState,
    },
    {
      text: "Write a story about a brave little wizard cat",
      state: "thinking" as OrbState,
    },
    {
      text: "Translate 'hello friend' to Hindi and Spanish",
      state: "speaking" as OrbState,
    },
  ];

  const handlePromptClick = (text: string, targetState: OrbState) => {
    setSimulatedPrompt(text);
    setOrbState(targetState);
  };

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <Navbar />

      {/* Hero Section */}
      <main className="flex-1">
        <section className="relative pt-12 pb-20 sm:pt-20 sm:pb-32 overflow-hidden">
          {/* Radial Top Glows */}
          <div className="absolute top-0 left-1/2 -translate-x-1/2 w-[800px] h-[400px] bg-gradient-to-b from-magical-purple/20 via-lavender/10 to-transparent blur-[120px] pointer-events-none -z-10" />

          <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
            <div className="text-center max-w-4xl mx-auto mb-10">
              {/* Release Tag */}
              <div className="inline-flex items-center gap-2 px-3.5 py-1.5 rounded-full magical-card border border-magical-purple/30 text-magical-purple text-xs font-bold mb-6 shadow-sm shadow-magical-purple/10">
                <span className="w-2 h-2 rounded-full bg-magical-purple animate-pulse" />
                <span>Jadugar Nimmy AI • Magical Personal AI Companion</span>
              </div>

              {/* Main Headline */}
              <h1 className="text-4xl sm:text-6xl lg:text-7xl font-extrabold tracking-tight text-soft-white mb-6 leading-[1.1] font-magical">
                Welcome to{" "}
                <span className="text-gradient-magical">Jadugar Nimmy AI</span>
              </h1>

              {/* Subtitle */}
              <p className="text-base sm:text-xl text-lavender/90 max-w-2xl mx-auto leading-relaxed mb-8">
                Turn your ideas into magic! Chat with Nimmy, your cute wizard
                companion, and explore magical AI tools for writing, coding,
                studying, translating, and more.
              </p>

              {/* CTA Action Buttons */}
              <div className="flex flex-col sm:flex-row items-center justify-center gap-4 mb-12">
                <Link
                  href="/chat"
                  id="hero-launch-dashboard-btn"
                  className="w-full sm:w-auto inline-flex items-center justify-center gap-2 px-6 py-4 rounded-2xl text-sm font-bold text-midnight-purple bg-gradient-to-r from-golden-accent via-soft-pink to-magical-purple hover:from-soft-pink hover:to-magical-purple shadow-xl shadow-magical-purple/30 hover:shadow-magical-purple/50 transition-all duration-200 cursor-pointer font-magical"
                >
                  <span>Start Creating Magic</span>
                  <ArrowRight className="w-4 h-4 group-hover:translate-x-1 transition-transform" />
                </Link>

                <a
                  href="#magic-tools"
                  className="w-full sm:w-auto inline-flex items-center justify-center gap-2 px-6 py-4 rounded-2xl text-sm font-bold text-midnight-purple magical-card hover:bg-magical-purple/10 hover:border-magical-purple/50 transition-all duration-200 font-magical"
                >
                  <span>Explore Magic Tools</span>
                </a>
              </div>
            </div>

            {/* Centerpiece: Three.js 3D Nimmy Orb */}
            <div className="relative max-w-2xl mx-auto flex flex-col items-center">
              <NimmyOrb3D
                initialState={orbState}
                onStateChange={(st) => setOrbState(st)}
                size="lg"
              />

              {/* Interactive Prompt Simulation Chips */}
              <div className="mt-8 w-full max-w-xl">
                <div className="text-center text-xs font-mono uppercase tracking-wider text-lavender/70 mb-3">
                  Click a prompt chip to see Nimmy react
                </div>
                <div className="flex flex-col gap-2">
                  {samplePrompts.map((p, idx) => (
                    <button
                      key={idx}
                      id={`sample-prompt-chip-${idx}`}
                      type="button"
                      onClick={() => handlePromptClick(p.text, p.state)}
                      className={`text-left text-xs p-4 rounded-2xl border transition-all duration-200 cursor-pointer flex items-center justify-between ${
                        simulatedPrompt === p.text
                          ? "magical-card border-magical-purple/50 text-white shadow-md shadow-magical-purple/20"
                          : "magical-card border-magical-purple/20 text-midnight-purple hover:border-magical-purple/40 hover:text-magical-purple"
                      }`}
                    >
                      <div className="flex items-center gap-2.5">
                        <Wand className="w-3.5 h-3.5 text-magical-purple shrink-0" />
                        <span>&quot;{p.text}&quot;</span>
                      </div>
                      <span className="text-[10px] uppercase font-mono px-2 py-0.5 rounded bg-magical-purple/20 text-magical-purple shrink-0">
                        {p.state}
                      </span>
                    </button>
                  ))}
                </div>
              </div>
            </div>

            {/* Telemetry Metrics Bar */}
            <div className="mt-20 max-w-5xl mx-auto grid grid-cols-2 md:grid-cols-4 gap-4">
              <div className="magical-card rounded-2xl p-4 text-center border-magical-purple/30">
                <div className="text-2xl sm:text-3xl font-extrabold text-magical-purple mb-1 font-magical">
                  10
                </div>
                <div className="text-xs text-midnight-purple/80 font-medium">
                  Magical Tools
                </div>
              </div>
              <div className="magical-card rounded-2xl p-4 text-center border-lavender/30">
                <div className="text-2xl sm:text-3xl font-extrabold text-lavender mb-1 font-magical">
                  13
                </div>
                <div className="text-xs text-midnight-purple/80 font-medium">
                  Enchanted Tables
                </div>
              </div>
              <div className="magical-card rounded-2xl p-4 text-center border-golden-accent/30">
                <div className="text-2xl sm:text-3xl font-extrabold text-golden-accent mb-1 font-magical">
                  &lt; 2ms
                </div>
                <div className="text-xs text-midnight-purple/80 font-medium">
                  Spell Latency
                </div>
              </div>
              <div className="magical-card rounded-2xl p-4 text-center border-soft-pink/30">
                <div className="text-2xl sm:text-3xl font-extrabold text-soft-pink mb-1 font-magical">
                  60 FPS
                </div>
                <div className="text-xs text-midnight-purple/80 font-medium">
                  Magical Frames
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Feature Bento Grid */}
        <FeatureGrid />

        {/* Magic Tools Section */}
        <section id="magic-tools" className="py-24 relative border-t border-magical-purple/20">
          <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
            <div className="text-center max-w-3xl mx-auto mb-16">
              <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-magical-purple/10 border border-magical-purple/20 text-magical-purple text-xs font-bold mb-4">
                <Wand2 className="w-3.5 h-3.5" />
                <span>Magic Toolbox</span>
              </div>
              <h2 className="text-3xl sm:text-5xl font-extrabold tracking-tight text-soft-white mb-4 font-magical">
                Magic Tools <span className="text-gradient-magical">Unlocked</span>
              </h2>
              <p className="text-base sm:text-lg text-lavender/90">
                Every tool speaks your language. Nimmy helps you create, learn,
                and discover — no typing required.
              </p>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
              {[
                {
                  title: "AI Chat",
                  desc: "Talk to Nimmy, your magical wizard companion.",
                  icon: "💬",
                  color: "border-magical-purple/30 text-magical-purple",
                },
                {
                  title: "Image Generator",
                  desc: "Create visual magic with your words.",
                  icon: "🎨",
                  color: "border-lavender/30 text-lavender",
                },
                {
                  title: "Content Writer",
                  desc: "Write stories, emails, and more with magic.",
                  icon: "✍️",
                  color: "border-golden-accent/30 text-golden-accent",
                },
                {
                  title: "Code Helper",
                  desc: "Code like a wizard with AI assistance.",
                  icon: "💻",
                  color: "border-soft-pink/30 text-soft-pink",
                },
                {
                  title: "Study Buddy",
                  desc: "Learn anything faster with Nimmy.",
                  icon: "📚",
                  color: "border-lavender/30 text-lavender",
                },
                {
                  title: "Translator",
                  desc: "Speak every language with Nimmy.",
                  icon: "🌐",
                  color: "border-magical-purple/30 text-magical-purple",
                },
                {
                  title: "Story Generator",
                  desc: "Weave magical tales together.",
                  icon: "📖",
                  color: "border-golden-accent/30 text-golden-accent",
                },
                {
                  title: "Summarizer",
                  desc: "Condense long text into magic.",
                  icon: "📋",
                  color: "border-soft-pink/30 text-soft-pink",
                },
              ].map((tool, idx) => (
                <motion.div
                  key={idx}
                  initial={{ opacity: 0, y: 20 }}
                  animate={{ opacity: 1, y: 0 }}
                  transition={{ delay: idx * 0.1 }}
                  className="magical-card rounded-2xl p-6 flex flex-col items-center text-center border-magical-purple/20 group hover:border-magical-purple/50"
                >
                  <div className="w-12 h-12 rounded-xl bg-cream-paper border border-magical-purple/20 flex items-center justify-center mb-4 group-hover:animate-sparkle transition-all duration-300">
                    <span className="text-2xl">{tool.icon}</span>
                  </div>
                  <h3 className="text-lg font-bold text-midnight-purple mb-2 font-magical">
                    {tool.title}
                  </h3>
                  <p className="text-sm text-midnight-purple/80">
                    {tool.desc}
                  </p>
                </motion.div>
              ))}
            </div>
          </div>
        </section>

        {/* Pricing Section */}
        <section id="pricing" className="py-24 relative">
          <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
            <div className="text-center max-w-3xl mx-auto mb-16">
              <h2 className="text-3xl sm:text-5xl font-extrabold tracking-tight text-soft-white mb-4 font-magical">
                Choose Your <span className="text-gradient-magical">Magic Plan</span>
              </h2>
              <p className="text-base sm:text-lg text-lavender/90">
                Simple, magical pricing for every kind of creator.
              </p>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-8 max-w-5xl mx-auto">
              {/* Free Plan */}
              <motion.div
                initial={{ opacity: 0, y: 20 }}
                animate={{ opacity: 1, y: 0 }}
                className="magical-card rounded-2xl p-8 border-magical-purple/30 relative"
              >
                <div className="flex items-center justify-between mb-6">
                  <Crown className="w-5 h-5 text-golden-accent" />
                  <span className="text-xs font-bold text-midnight-purple uppercase tracking-wider">Free</span>
                </div>
                <div className="text-4xl font-bold text-midnight-purple mb-4 font-magical">
                  ₹0 <span className="text-lg text-midnight-purple/60">/month</span>
                </div>
                <ul className="space-y-3 mb-8">
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Basic AI chat
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Limited daily usage
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Save to library
                  </li>
                </ul>
                <Link
                  href="#get-started"
                  className="w-full py-3 rounded-2xl text-center text-magical-purple font-bold border border-magical-purple transition-colors"
                >
                  Get Started Free
                </Link>
              </motion.div>

              {/* Pro Plan */}
              <motion.div
                initial={{ opacity: 0, y: 20 }}
                animate={{ opacity: 1, y: 0 }}
                transition={{ delay: 0.1 }}
                className="magical-card rounded-2xl p-8 border-golden-accent/40 relative glow-gold"
              >
                <div className="absolute -top-4 left-1/2 -translate-x-1/2">
                  <span className="px-2 py-0.5 rounded-full bg-golden-accent text-midnight-purple text-[10px] font-bold uppercase">
                    Most Popular
                  </span>
                </div>
                <div className="flex items-center justify-between mb-6">
                  <Crown className="w-5 h-5 text-golden-accent" />
                  <span className="text-xs font-bold text-midnight-purple uppercase tracking-wider">Pro</span>
                </div>
                <div className="text-4xl font-bold text-midnight-purple mb-4 font-magical">
                  ₹299 <span className="text-lg text-midnight-purple/60">/month</span>
                </div>
                <ul className="space-y-3 mb-8">
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Unlimited AI chat
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Premium magic tools
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Ad-free experience
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Priority support
                  </li>
                </ul>
                <Link
                  href="#get-pro"
                  className="w-full py-3 rounded-2xl text-center text-soft-white font-bold bg-gradient-to-r from-magical-purple to-soft-pink shadow-lg shadow-magical-purple/30 hover:shadow-magical-purple/50 transition-colors"
                >
                  Go Pro
                </Link>
              </motion.div>

              {/* Ultimate Plan */}
              <motion.div
                initial={{ opacity: 0, y: 20 }}
                animate={{ opacity: 1, y: 0 }}
                transition={{ delay: 0.2 }}
                className="magical-card rounded-2xl p-8 border-soft-pink/30"
              >
                <div className="flex items-center justify-between mb-6">
                  <Crown className="w-5 h-5 text-soft-pink" />
                  <span className="text-xs font-bold text-midnight-purple uppercase tracking-wider">Ultimate</span>
                </div>
                <div className="text-4xl font-bold text-midnight-purple mb-4 font-magical">
                  ₹999 <span className="text-lg text-midnight-purple/60">/month</span>
                </div>
                <ul className="space-y-3 mb-8">
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    All Pro features
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Highest usage limits
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Priority processing
                  </li>
                  <li className="flex items-center gap-2 text-midnight-purple/80 text-sm">
                    <CheckCircle2 className="w-3 h-3 text-magical-purple" />
                    Exclusive magic features
                  </li>
                </ul>
                <Link
                  href="#get-ultimate"
                  className="w-full py-3 rounded-2xl text-center text-soft-white font-bold border border-magical-purple transition-colors"
                >
                  Go Ultimate
                </Link>
              </motion.div>
            </div>
          </div>
        </section>

        {/* About Section */}
        <section id="about" className="py-24 relative border-t border-magical-purple/20">
          <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
            <div className="grid md:grid-cols-2 gap-12 items-center">
              <div className="magical-card rounded-2xl p-8 border-magical-purple/30">
                <h2 className="text-2xl sm:text-4xl font-extrabold tracking-tight text-midnight-purple mb-4 font-magical">
                  Meet <span className="text-gradient-magical">Nimmy</span>
                </h2>
                <p className="text-midnight-purple/80 mb-6">
                  Nimmy is your cute wizard companion who lives in your pocket.
                  With a magical hat, glowing wand, and tiny black cat sidekick,
                  Nimmy helps you turn everyday tasks into enchanting adventures.
                </p>
                <ul className="space-y-3">
                  <li className="flex items-center gap-3 text-midnight-purple/90 text-sm font-medium">
                    <Star className="w-4 h-4 text-golden-accent" />
                    Voice-first AI conversations
                  </li>
                  <li className="flex items-center gap-3 text-midnight-purple/90 text-sm font-medium">
                    <Star className="w-4 h-4 text-golden-accent" />
                    Magical AI tools for every need
                  </li>
                  <li className="flex items-center gap-3 text-midnight-purple/90 text-sm font-medium">
                    <Star className="w-4 h-4 text-golden-accent" />
                    Your personal creative library
                  </li>
                  <li className="flex items-center gap-3 text-midnight-purple/90 text-sm font-medium">
                    <Star className="w-4 h-4 text-golden-accent" />
                    Privacy-first, always
                  </li>
                </ul>
              </div>

              <div className="magical-card rounded-2xl p-8 border-soft-pink/30">
                <div className="flex justify-center mb-6">
                  <BookOpen className="w-16 h-16 text-magical-purple animate-float" />
                </div>
                <h3 className="text-xl font-bold text-midnight-purple mb-4 font-magical text-center">
                  Your Magical Journey
                </h3>
                <p className="text-midnight-purple/80 text-center mb-6">
                  From setting reminders to generating stories, Nimmy weaves
                  AI magic into your daily life — all with a friendly wizard
                  smile.
                </p>
              </div>
            </div>
          </div>
        </section>

        {/* FAQ Section */}
        <section id="faq" className="py-24 relative">
          <div className="max-w-3xl mx-auto px-4 sm:px-6 lg:px-8">
            <div className="text-center mb-12">
              <h2 className="text-3xl sm:text-5xl font-extrabold tracking-tight text-soft-white mb-4 font-magical">
                Frequently <span className="text-gradient-magical">Asked</span>
              </h2>
            </div>

            <div className="space-y-4">
              {[
                {
                  q: "What is Jadugar Nimmy AI?",
                  a: "Jadugar Nimmy AI is your magical AI companion — a cute wizard who helps you chat, create, learn, and organize using voice and text.",
                },
                {
                  q: "How does the voice assistant work?",
                  a: "Say \"Hey Nimmy\" to awaken voice mode. Nimmy listens, understands your intent, confirms before acting, and responds with friendly wizard charm.",
                },
                {
                  q: "Is my data private?",
                  a: "Yes. Nimmy uses local storage by default and only syncs to the cloud when you sign in. Your conversations are yours alone.",
                },
                {
                  q: "Can I use Nimmy for free?",
                  a: "Yes! The free plan includes basic AI chat and limited daily tool usage. Upgrade to Pro or Ultimate for more magic.",
                },
              ].map((item, idx) => (
                <motion.div
                  key={idx}
                  initial={{ opacity: 0, y: 10 }}
                  animate={{ opacity: 1, y: 0 }}
                  className="magical-card rounded-xl p-6 border-magical-purple/20"
                >
                  <button
                    onClick={() => {}}
                    className="w-full flex items-center justify-between text-left"
                  >
                    <h3 className="text-lg font-bold text-midnight-purple font-magical">
                      {item.q}
                    </h3>
                    <Wand2 className="w-4 h-4 text-magical-purple" />
                  </button>
                  <p className="mt-3 text-midnight-purple/80 text-sm">
                    {item.a}
                  </p>
                </motion.div>
              ))}
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer className="border-t border-magical-purple/20 bg-midnight-purple py-12">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 flex flex-col sm:flex-row items-center justify-between gap-6">
          <div className="flex items-center gap-3">
            <div className="w-8 h-8 rounded-xl bg-magical-purple/20 border border-magical-purple/40 flex items-center justify-center">
              <Sparkles className="w-4 h-4 text-golden-accent" />
            </div>
            <div>
              <span className="font-bold text-sm text-soft-white font-magical">JADUGAR NIMMY AI</span>
              <span className="text-xs text-lavender/80 ml-2">
                Magic Begins With Nimmy
              </span>
            </div>
          </div>

          <div className="text-xs text-lavender/80 text-center sm:text-right">
            Connected to GitHub repository{" "}
            <a
              href="https://github.com/Mannish2323/nimmy"
              target="_blank"
              rel="noopener noreferrer"
              className="text-magical-purple hover:text-golden-accent underline inline-flex items-center gap-1"
            >
              <span>Mannish2323/nimmy</span>
              <ExternalLink className="w-3 h-3" />
            </a>
          </div>
        </div>
      </footer>
    </div>
  );
}
