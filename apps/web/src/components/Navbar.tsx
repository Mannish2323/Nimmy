"use client";

import React from "react";
import Link from "next/link";
import { ArrowRight, Droplets } from "lucide-react";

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
    <header className="sticky top-0 z-50 w-full border-b border-white/10 bg-[#060a14]/80 backdrop-blur-2xl">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 h-16 flex items-center justify-between gap-4">
        {/* Brand Logo */}
        <Link href="/" className="flex items-center gap-3 group shrink-0">
          <div className="relative flex items-center justify-center w-9 h-9 rounded-2xl bg-gradient-to-br from-sky-400 via-cyan-500 to-indigo-600 p-[1px] shadow-lg shadow-sky-500/25 group-hover:shadow-sky-400/45 transition-all duration-300">
            <div className="w-full h-full bg-[#091124] rounded-[14px] flex items-center justify-center">
              <Droplets className="w-4 h-4 text-sky-300 group-hover:scale-110 transition-transform duration-300" />
            </div>
          </div>
          <div className="flex flex-col">
            <div className="flex items-center gap-2">
              <span className="font-bold text-base tracking-tight text-white">
                NIMMY
              </span>
              <span className="px-1.5 py-0.5 text-[10px] font-semibold tracking-wider uppercase rounded-md bg-sky-500/15 text-sky-300 border border-sky-400/30">
                Hydro OS
              </span>
            </div>
            <span className="text-[10px] text-slate-400 font-mono hidden sm:block">
              Voice-First Personal AI OS
            </span>
          </div>
        </Link>

        {/* Navigation Links */}
        <nav className="hidden md:flex items-center gap-7 text-sm font-medium text-slate-300">
          <Link href="/chat" className="hover:text-sky-300 transition-colors">
            AI Chat
          </Link>
          <Link href="/studio" className="hover:text-sky-300 transition-colors">
            Companion Studio
          </Link>
          <Link href="/tools" className="hover:text-sky-300 transition-colors">
            Tools
          </Link>
          <Link href="/library" className="hover:text-sky-300 transition-colors">
            Memory Vault
          </Link>
          <Link
            href="/dashboard"
            className="hover:text-sky-300 transition-colors flex items-center gap-1.5"
          >
            <span>Console</span>
            <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 animate-pulse" />
          </Link>
        </nav>

        {/* Right CTA Actions */}
        <div className="flex items-center gap-2.5 shrink-0">
          <a
            href="https://github.com/Mannish2323/nimmy"
            target="_blank"
            rel="noopener noreferrer"
            className="hidden sm:flex items-center gap-1.5 px-3 py-1.5 rounded-xl text-xs font-medium text-slate-300 hover:text-white bg-white/[0.04] hover:bg-white/[0.08] border border-white/10 transition-all"
          >
            <GithubIcon className="w-3.5 h-3.5 text-sky-300" />
            <span>GitHub</span>
          </a>

          <Link
            href="/dashboard"
            id="nav-launch-dashboard-btn"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl text-xs font-semibold text-white bg-gradient-to-r from-sky-500 to-indigo-600 hover:from-sky-400 hover:to-indigo-500 shadow-lg shadow-sky-500/25 transition-all cursor-pointer"
          >
            <span>Open Console</span>
            <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        </div>
      </div>
    </header>
  );
}
