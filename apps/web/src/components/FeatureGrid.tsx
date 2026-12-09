"use client";

import React from "react";
import Link from "next/link";
import {
  Mic,
  Brain,
  CalendarCheck,
  ShieldCheck,
  Lock,
  Layers,
  Sparkles,
  ArrowUpRight,
} from "lucide-react";

interface FeatureCardProps {
  title: string;
  subtitle: string;
  description: string;
  icon: React.ComponentType<{ className?: string; style?: React.CSSProperties }>;
  tag: string;
  color: string;
  href: string;
}

function FeatureCard({
  title,
  subtitle,
  description,
  icon: Icon,
  tag,
  color,
  href,
}: FeatureCardProps) {
  return (
    <Link
      href={href}
      className="hydro-glass rounded-3xl p-6 sm:p-7 flex flex-col justify-between relative overflow-hidden group cursor-pointer"
    >
      <div
        className="absolute -top-10 -right-10 w-36 h-36 rounded-full blur-[64px] opacity-0 group-hover:opacity-35 transition-opacity duration-500 pointer-events-none"
        style={{ backgroundColor: color }}
      />

      <div>
        <div className="flex items-center justify-between mb-5">
          <div
            className="w-11 h-11 rounded-2xl flex items-center justify-center border border-white/10 transition-transform duration-300 group-hover:scale-105"
            style={{ backgroundColor: `${color}1a` }}
          >
            <Icon className="w-5 h-5" style={{ color }} />
          </div>
          <span className="text-[10px] font-mono uppercase tracking-wider px-2.5 py-1 rounded-full bg-white/[0.04] text-slate-300 border border-white/10">
            {tag}
          </span>
        </div>

        <h3 className="text-lg font-bold text-white mb-1.5 tracking-tight group-hover:text-sky-200 transition-colors">
          {title}
        </h3>
        <p className="text-xs font-medium text-sky-300/80 mb-3">{subtitle}</p>
        <p className="text-sm text-slate-400 leading-relaxed">{description}</p>
      </div>

      <div className="mt-6 pt-4 border-t border-white/[0.07] flex items-center justify-between text-xs text-slate-400 group-hover:text-sky-200 transition-colors">
        <span className="font-medium">Open module</span>
        <ArrowUpRight className="w-4 h-4 transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
      </div>
    </Link>
  );
}

export default function FeatureGrid() {
  return (
    <section id="features" className="py-20 relative">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
        <div className="text-center max-w-2xl mx-auto mb-14">
          <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-sky-500/10 border border-sky-400/25 text-sky-300 text-xs font-semibold mb-4">
            <Sparkles className="w-3.5 h-3.5" />
            <span>Core Architecture</span>
          </div>
          <h2 className="text-3xl sm:text-5xl font-bold tracking-tight text-white mb-4">
            Engineered for{" "}
            <span className="text-gradient-magical">Controlled Action</span>
          </h2>
          <p className="text-sm sm:text-base text-slate-400">
            Every command flows from voice or text through intent parsing,
            context retrieval, and explicit user confirmation before touching
            persistent state.
          </p>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5">
          <FeatureCard
            title="Hydro Voice & Orb UI"
            subtitle="STT + TTS + Live Visual State"
            description="Speech capture paired with a real state-driven Hydro liquid sphere across idle, listening, thinking, and speaking states."
            icon={Mic}
            tag="Voice / Orb"
            color="#38bdf8"
            href="/chat"
          />

          <FeatureCard
            title="Semantic Memory Vault"
            subtitle="Structured & Editable Knowledge"
            description="Stores explicit user preferences, goals, projects, and corrections with search, audit history, and priority ordering."
            icon={Brain}
            tag="Memory"
            color="#818cf8"
            href="/library"
          />

          <FeatureCard
            title="Tasks, Reminders & Agenda"
            subtitle="Controlled Scheduling Tools"
            description="Create, edit, reschedule, and complete reminders or tasks through typed tool proposals that record an audit trail."
            icon={CalendarCheck}
            tag="Productivity"
            color="#34d399"
            href="/dashboard"
          />

          <FeatureCard
            title="Confirmation Gate & Audit"
            subtitle="User Control Before Mutation"
            description="Sensitive or state-changing actions propose a summary card for confirm, edit, or cancel—never silently mutating data."
            icon={ShieldCheck}
            tag="Safety"
            color="#fbbf24"
            href="/dashboard"
          />

          <FeatureCard
            title="FastAPI Cognitive Brain"
            subtitle="Intent, Context & Knowledge Routing"
            description="Modular Python AI backend powering chat reasoning, multi-turn corrections, timeline queries, and tool validation."
            icon={Layers}
            tag="AI Brain"
            color="#22d3ee"
            href="/tools"
          />

          <FeatureCard
            title="User-Scoped Isolation & Offline"
            subtitle="RLS + Honest Fallback"
            description="Device and Supabase-scoped isolation with clear offline status notices instead of fabricated data when disconnected."
            icon={Lock}
            tag="Security"
            color="#f472b6"
            href="/dashboard"
          />
        </div>
      </div>
    </section>
  );
}
