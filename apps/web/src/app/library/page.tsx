"use client";

import React, { useState, useEffect } from "react";
import Link from "next/link";
import { fetchMemories } from "@/lib/api";
import type { MemoryNode } from "@/lib/api";
import {
  Sparkles,
  Search,
  Trash2,
  Download,
  BookOpen,
  Wand2,
  Folder,
  Star,
} from "lucide-react";
import { JadugarButton, JadugarCard } from "@/components/JadugarComponents";

export default function MyLibrary() {
  const [memories, setMemories] = useState<MemoryNode[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [searchQuery, setSearchQuery] = useState("");

  useEffect(() => {
    loadMemories();
  }, [searchQuery]);

  async function loadMemories() {
    setIsLoading(true);
    try {
      const data = await fetchMemories(searchQuery);
      setMemories(data);
    } catch {
      setMemories([]);
    } finally {
      setIsLoading(false);
    }
  }

  const filteredMemories = memories.filter(
    (m) =>
      m.content.toLowerCase().includes(searchQuery.toLowerCase()) ||
      m.category.toLowerCase().includes(searchQuery.toLowerCase())
  );

  const categoryColors: Record<string, string> = {
    profile: "border-magical-purple/30 text-magical-purple",
    preference: "border-lavender/30 text-lavender",
    goal: "border-golden-accent/30 text-golden-accent",
    project: "border-soft-pink/30 text-soft-pink",
    knowledge: "border-magical-purple/30 text-magical-purple",
    idea: "border-lavender/30 text-lavender",
    event: "border-golden-accent/30 text-golden-accent",
    correction: "border-soft-pink/30 text-soft-pink",
  };

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <Link href="/" className="fixed top-4 left-4 z-50">
        <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all">
          ← Back to Home
        </button>
      </Link>

      <div className="flex-1 max-w-5xl mx-auto w-full p-4 sm:p-6 lg:p-8">
        {/* Header */}
        <div className="mb-8 flex flex-col items-center text-center">
          <div className="w-16 h-16 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-4">
            <BookOpen className="w-8 h-8 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple mb-2 font-magical">
            My Magical Library
          </h1>
          <p className="text-lavender/90 text-sm">
            Your saved creations, conversations, and memories
          </p>
        </div>

        {/* Search */}
        <div className="mb-8">
          <div className="relative">
            <Search className="w-4 h-4 text-magical-purple absolute left-3 top-3" />
            <input
              type="text"
              placeholder="Search your library..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="w-full px-4 py-3 rounded-2xl bg-cream-paper border border-magical-purple/30 text-midnight-purple focus:border-magical-purple focus:outline-none transition-all placeholder-text-midnight-purple/50"
            />
          </div>
        </div>

        {isLoading ? (
          <div className="flex flex-col items-center justify-center h-64 text-center">
            <Wand2 className="w-8 h-8 text-magical-purple mb-4 animate-float" />
            <p className="text-midnight-purple text-sm font-medium">
              Nimmy is gathering your memories…
            </p>
          </div>
        ) : filteredMemories.length === 0 ? (
          <div className="flex flex-col items-center justify-center h-64 text-center magical-card p-8">
            <Sparkles className="w-12 h-12 text-magical-purple/40 mb-4 animate-sparkle" />
            <h3 className="text-lg font-bold text-midnight-purple font-magical">
              No memories yet
            </h3>
            <p className="text-midnight-purple/80 text-sm mt-2">
              Start chatting with Nimmy to save your first memory.
            </p>
            <Link
              href="/chat"
              className="mt-4 inline-flex items-center gap-2 px-4 py-2 rounded-xl text-magical-purple font-bold border border-magical-purple hover:bg-magical-purple/10 transition-all"
            >
              Start Chatting <Wand2 className="w-4 h-4" />
            </Link>
          </div>
        ) : (
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-6">
            {filteredMemories.map((memory) => {
              const colorClass =
                categoryColors[memory.category] ||
                "border-magical-purple/30 text-magical-purple";
              return (
                <div
                  key={memory.id}
                  className="magical-card rounded-2xl p-6 hover:border-magical-purple/50 transition-all group"
                >
                  <div className="flex items-start justify-between mb-4">
                    <span
                      className={`px-2 py-1 rounded text-[10px] font-bold uppercase ${colorClass}`}
                    >
                      {memory.category}
                    </span>
                    <div className="flex items-center gap-1">
                      <Star className="w-3 h-3 text-golden-accent fill-current" />
                      <span className="text-[10px] text-midnight-purple/60">
                        {memory.confidence_tier}
                      </span>
                    </div>
                  </div>
                  <p className="text-midnight-purple/90 text-sm leading-relaxed mb-4">
                    {memory.content}
                  </p>
                  <div className="flex items-center justify-between pt-4 border-t border-magical-purple/20">
                    <span className="text-[10px] text-midnight-purple/60 font-medium">
                      {memory.source_name || memory.source_type || "Nimmy"}
                    </span>
                    <div className="flex items-center gap-2">
                      <button
                        className="p-1.5 rounded hover:bg-magical-purple/20 transition-colors"
                        title="Download"
                      >
                        <Download className="w-3 h-3 text-magical-purple" />
                      </button>
                      <button
                        className="p-1.5 rounded hover:bg-red-500/20 transition-colors"
                        title="Delete"
                      >
                        <Trash2 className="w-3 h-3 text-red-500/80" />
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}

        {/* Stats */}
        <div className="mt-12 grid grid-cols-3 gap-6">
          <div className="magical-card rounded-2xl p-6 border-magical-purple/30 text-center">
            <div className="text-2xl font-bold text-magical-purple font-magical">
              {memories.length}
            </div>
            <div className="text-xs text-midnight-purple/60">Total Memories</div>
          </div>
          <div className="magical-card rounded-2xl p-6 border-lavender/30 text-center">
            <div className="text-2xl font-bold text-lavender font-magical">
              {new Set(memories.map((m) => m.category)).size}
            </div>
            <div className="text-xs text-midnight-purple/60">Categories</div>
          </div>
          <div className="magical-card rounded-2xl p-6 border-golden-accent/30 text-center">
            <div className="text-2xl font-bold text-golden-accent font-magical">
              {memories.filter((m) => m.user_confirmed).length}
            </div>
            <div className="text-xs text-midnight-purple/60">Confirmed</div>
          </div>
        </div>
      </div>
    </div>
  );
}
