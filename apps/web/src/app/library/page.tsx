"use client";

import React, { useState, useEffect, useCallback } from "react";
import Link from "next/link";
import {
  apiErrorMessage,
  fetchMemories,
  createMemory,
  deleteMemory,
  type MemoryNode,
} from "@/lib/api";
import {
  Sparkles,
  Search,
  Trash2,
  Download,
  BookOpen,
  Wand2,
  Star,
  Plus,
} from "lucide-react";

export default function MyLibrary() {
  const [memories, setMemories] = useState<MemoryNode[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [offlineError, setOfflineError] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [newContent, setNewContent] = useState("");
  const [newCategory, setNewCategory] = useState("preference");

  const loadMemories = useCallback(async () => {
    try {
      const data = await fetchMemories(searchQuery || undefined);
      setMemories(data);
      setOfflineError(null);
    } catch (error: unknown) {
      setOfflineError(apiErrorMessage(error, "Memories could not be loaded. Try again."));
    } finally {
      setIsLoading(false);
    }
  }, [searchQuery]);

  useEffect(() => {
    let active = true;
    (async () => {
      try {
        const data = await fetchMemories(searchQuery || undefined);
        if (active) {
          setMemories(data);
          setOfflineError(null);
        }
      } catch (error: unknown) {
        if (active) {
          setOfflineError(apiErrorMessage(error, "Memories could not be loaded. Try again."));
        }
      } finally {
        if (active) setIsLoading(false);
      }
    })();
    return () => {
      active = false;
    };
  }, [searchQuery]);

  const handleAdd = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newContent.trim()) return;
    try {
      await createMemory({ category: newCategory, content: newContent.trim() });
      setNewContent("");
      await loadMemories();
    } catch (error: unknown) {
      setOfflineError(apiErrorMessage(error, "The memory was not saved. Your draft is still here."));
    }
  };

  const handleDelete = async (id: string) => {
    try {
      await deleteMemory(id);
      setMemories((prev) => prev.filter((m) => m.id !== id));
    } catch (error: unknown) {
      setOfflineError(apiErrorMessage(error, "Deletion is unconfirmed. Reload your memories before retrying."));
    }
  };

  const handleDownload = (memory: MemoryNode) => {
    const blob = new Blob([JSON.stringify(memory, null, 2)], {
      type: "application/json",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `nimmy-memory-${memory.id}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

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
        <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all cursor-pointer">
          ← Back to Home
        </button>
      </Link>

      <div className="flex-1 max-w-5xl mx-auto w-full p-4 sm:p-6 lg:p-8 pt-16">
        <div className="mb-8 flex flex-col items-center text-center">
          <div className="w-16 h-16 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-4">
            <BookOpen className="w-8 h-8 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple mb-2 font-magical">
            My Magical Library
          </h1>
          <p className="text-lavender/90 text-sm">
            Persistent semantic memories with provenance & confidence tiers
          </p>
        </div>

        <form onSubmit={handleAdd} className="mb-4 flex flex-wrap gap-2">
          <select
            value={newCategory}
            onChange={(e) => setNewCategory(e.target.value)}
            className="px-3 py-2.5 rounded-xl bg-cream-paper border border-magical-purple/30 text-midnight-purple text-xs font-bold"
          >
            <option value="preference">Preference</option>
            <option value="goal">Goal</option>
            <option value="project">Project</option>
            <option value="knowledge">Knowledge</option>
            <option value="idea">Idea</option>
            <option value="profile">Profile</option>
          </select>
          <input
            type="text"
            value={newContent}
            onChange={(e) => setNewContent(e.target.value)}
            placeholder="Save a new explicit memory..."
            className="flex-1 min-w-[200px] px-4 py-2.5 rounded-xl bg-cream-paper border border-magical-purple/30 text-midnight-purple text-sm"
          />
          <button
            type="submit"
            className="px-4 py-2.5 rounded-xl bg-magical-purple text-white text-xs font-bold flex items-center gap-1 cursor-pointer"
          >
            <Plus className="w-4 h-4" />
            Save
          </button>
        </form>

        <div className="mb-8 relative">
          <Search className="w-4 h-4 text-magical-purple absolute left-3.5 top-3.5" />
          <input
            type="text"
            placeholder="Search your library..."
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            className="w-full pl-10 pr-4 py-3 rounded-2xl bg-cream-paper border border-magical-purple/30 text-midnight-purple focus:border-magical-purple focus:outline-none"
          />
        </div>

        {offlineError && (
          <div className="mb-6 p-4 rounded-xl bg-amber-100 text-amber-900 text-xs font-semibold">
            {offlineError}
          </div>
        )}

        {isLoading ? (
          <div className="flex flex-col items-center justify-center h-64 text-center">
            <Wand2 className="w-8 h-8 text-magical-purple mb-4 animate-float" />
            <p className="text-midnight-purple text-sm font-medium">
              Nimmy is gathering your memories…
            </p>
          </div>
        ) : memories.length === 0 ? (
          <div className="flex flex-col items-center justify-center h-64 text-center magical-card p-8">
            <Sparkles className="w-12 h-12 text-magical-purple/40 mb-4 animate-sparkle" />
            <h3 className="text-lg font-bold text-midnight-purple font-magical">
              No memories yet
            </h3>
            <p className="text-midnight-purple/80 text-sm mt-2">
              Save one above or chat with Nimmy to build your vault.
            </p>
            <Link
              href="/chat"
              className="mt-4 inline-flex items-center gap-2 px-4 py-2 rounded-xl text-magical-purple font-bold border border-magical-purple hover:bg-magical-purple/10"
            >
              Start Chatting <Wand2 className="w-4 h-4" />
            </Link>
          </div>
        ) : (
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-6">
            {memories.map((memory) => {
              const colorClass =
                categoryColors[memory.category] ||
                "border-magical-purple/30 text-magical-purple";
              return (
                <div
                  key={memory.id}
                  className="magical-card rounded-2xl p-6 hover:border-magical-purple/50 transition-all"
                >
                  <div className="flex items-start justify-between mb-4">
                    <span className={`px-2 py-1 rounded text-[10px] font-bold uppercase ${colorClass}`}>
                      {memory.category}
                    </span>
                    <div className="flex items-center gap-1">
                      <Star className="w-3 h-3 text-golden-accent fill-current" />
                      <span className="text-[10px] text-midnight-purple/60">
                        {memory.confidence_tier || "high"}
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
                        type="button"
                        onClick={() => handleDownload(memory)}
                        className="p-1.5 rounded hover:bg-magical-purple/20 cursor-pointer"
                        title="Export JSON"
                      >
                        <Download className="w-3.5 h-3.5 text-magical-purple" />
                      </button>
                      <button
                        type="button"
                        onClick={() => handleDelete(memory.id)}
                        className="p-1.5 rounded hover:bg-red-500/20 cursor-pointer"
                        title="Delete"
                      >
                        <Trash2 className="w-3.5 h-3.5 text-red-500/80" />
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
}
