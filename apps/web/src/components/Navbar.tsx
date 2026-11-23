"use client";

import React from "react";
import Link from "next/link";
import { Sparkles, ArrowRight, Activity, Shield, Star, Wand2 } from "lucide-react";

function GithubIcon({ className = "w-4 h-4" }: { className?: string }) {
  return (
    <svg
      className={className}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4" />
      <path d="M9 18c-4.51 2-5-2-7-2" />
    </svg>
  );
}

export default function Navbar() {
  return (
    <header className="sticky top-0 z-50 w-full border-b border-magical-purple/20 bg-midnight-purple/85 backdrop-blur-xl">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 h-16 flex items-center justify-between">
        {/* Brand Logo */}
        <Link href="/" className="flex items-center gap-3 group">
          <div className="relative flex items-center justify-center w-10 h-10 rounded-2xl bg-gradient-to-br from-magical-purple via-soft-pink to-lavender p-0.5 shadow-lg shadow-magical-purple/20 group-hover:shadow-magical-purple/40 transition-all duration-300">
            <div className="w-full h-full bg-cream-paper rounded-[10px] flex items-center justify-center">
              <Star className="w-5 h-5 text-golden-accent group-hover:scale-110 transition-transform duration-300" />
            </div>
          </div>
          <div className="flex flex-col">
            <div className="flex items-center gap-2">
              <span className="font-bold text-lg tracking-tight text-soft-white font-magical">
                JADUGAR NIMMY
              </span>
              <span className="px-1.5 py-0.5 text-[10px] font-semibold tracking-wider uppercase rounded bg-magical-purple/15 text-golden-accent border border-magical-purple/30">
                Magical AI
              </span>
            </div>
            <span className="text-[10px] text-lavender/90 font-mono">
              Magic Begins With Nimmy
            </span>
          </div>
        </Link>

        {/* Navigation Links */}
        <nav className="hidden md:flex items-center gap-7 text-sm font-medium text-lavender/90">
          <a
            href="#features"
            className="hover:text-golden-accent transition-colors duration-200"
          >
            Features
          </a>
          <a
            href="#magic-tools"
            className="hover:text-golden-accent transition-colors duration-200"
          >
            Magic Tools
          </a>
          <a
            href="#voice-assistant"
            className="hover:text-golden-accent transition-colors duration-200"
          >
            Voice Assistant
          </a>
          <Link
            href="/library"
            className="hover:text-golden-accent transition-colors duration-200 flex items-center gap-1.5"
          >
            <span>My Library</span>
            <span className="px-1.5 py-0.2 text-[9px] font-sans font-semibold rounded bg-magical-purple/20 text-golden-accent border border-magical-purple/30">
              ✨ Saved
            </span>
          </Link>
          <Link
            href="/dashboard"
            className="hover:text-golden-accent transition-colors duration-200 flex items-center gap-1.5"
          >
            <span>Dashboard</span>
            <span className="w-1.5 h-1.5 rounded-full bg-golden-accent animate-pulse" />
          </Link>
        </nav>

        {/* Right CTA Actions */}
        <div className="flex items-center gap-3">
          <a
            href="https://github.com/Mannish2323/nimmy"
            target="_blank"
            rel="noopener noreferrer"
            className="hidden sm:flex items-center gap-2 px-3 py-1.5 rounded-xl text-xs font-medium text-lavender/90 hover:text-soft-white magical-card hover:bg-magical-purple/10 transition-all duration-200"
          >
            <GithubIcon className="w-4 h-4 text-golden-accent" />
            <span>GitHub</span>
          </a>

          <Link
            href="/dashboard"
            id="nav-launch-dashboard-btn"
            className="relative group inline-flex items-center gap-2 px-4 py-2 rounded-2xl text-xs font-semibold text-midnight-purple bg-gradient-to-r from-magical-purple via-lavender to-golden-accent hover:from-magical-purple hover:to-soft-pink shadow-xl shadow-magical-purple/30 hover:shadow-magical-purple/50 transition-all duration-200 cursor-pointer"
          >
            <span>Launch Magic</span>
            <ArrowRight className="w-3.5 h-3.5 group-hover:translate-x-0.5 transition-transform duration-200" />
          </Link>
        </div>
      </div>
    </header>
  );
}
