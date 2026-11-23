"use client";

import React, { useState } from "react";
import Link from "next/link";
import { ArrowLeft, BookOpen, Feather, Sparkles, Check, Trash2, Search, Heart } from "lucide-react";

interface PaperNote {
  id: string;
  title: string;
  content: string;
  category: "journal" | "thought" | "plan";
  date: string;
  likes: number;
}

export default function PaperUIPage() {
  const [notes, setNotes] = useState<PaperNote[]>([
    {
      id: "1",
      title: "First Reflections on Nimmy",
      content:
        "Building a voice-first operating system changes the tactile relationship between human and thought. In this paper view, thoughts feel permanent, deliberate, and calm.",
      category: "journal",
      date: "Monday, Nov 23, 2026",
      likes: 12,
    },
    {
      id: "2",
      title: "Tactile Paper Principles",
      content:
        "Paper is quiet. It doesn't scream with notifications or flash vibrant neon glow. It holds your words gently with deckled edges and ink-black sincerity.",
      category: "thought",
      date: "Sunday, Nov 22, 2026",
      likes: 8,
    },
    {
      id: "3",
      title: "Weekly Creative Roadmap",
      content:
        "1. Complete multi-language voice tutor for Japanese and French.\n2. Verify lockscreen activation on Android.\n3. Keep the user interface neat, clean, and distraction-free.",
      category: "plan",
      date: "Saturday, Nov 21, 2026",
      likes: 15,
    },
  ]);

  const [newTitle, setNewTitle] = useState("");
  const [newContent, setNewContent] = useState("");
  const [newCategory, setNewCategory] = useState<"journal" | "thought" | "plan">("journal");
  const [filter, setFilter] = useState<string>("all");
  const [search, setSearch] = useState("");

  const handleAddNote = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newContent.trim()) return;

    const newNote: PaperNote = {
      id: Date.now().toString(),
      title: newTitle.trim() || "Untitled Note",
      content: newContent.trim(),
      category: newCategory,
      date: new Date().toLocaleDateString("en-US", {
        weekday: "long",
        month: "short",
        day: "numeric",
        year: "numeric",
      }),
      likes: 1,
    };

    setNotes([newNote, ...notes]);
    setNewTitle("");
    setNewContent("");
  };

  const handleDelete = (id: string) => {
    setNotes(notes.filter((n) => n.id !== id));
  };

  const filteredNotes = notes.filter((n) => {
    const matchesFilter = filter === "all" || n.category === filter;
    const matchesSearch =
      n.title.toLowerCase().includes(search.toLowerCase()) ||
      n.content.toLowerCase().includes(search.toLowerCase());
    return matchesFilter && matchesSearch;
  });

  return (
    <div className="min-h-screen bg-[#F7F4EE] text-[#1C1917] font-serif selection:bg-[#E8E2D2] selection:text-[#1C1917]">
      {/* Editorial Header */}
      <header className="border-b border-[#E7E2D6] bg-[#FAF8F5]/90 sticky top-0 z-40 backdrop-blur-md">
        <div className="max-w-5xl mx-auto px-6 h-18 flex items-center justify-between">
          <div className="flex items-center gap-4">
            <Link
              href="/"
              className="inline-flex items-center gap-2 text-sm font-sans font-medium text-[#78716C] hover:text-[#1C1917] transition-colors"
            >
              <ArrowLeft className="w-4 h-4" />
              <span>Back to Studio</span>
            </Link>
            <div className="h-4 w-px bg-[#D6CEBF]" />
            <div className="flex items-center gap-2">
              <span className="text-xl">📜</span>
              <span className="font-bold text-lg tracking-tight text-[#1C1917]">
                Nimmy Paper Edition
              </span>
              <span className="text-xs font-sans uppercase tracking-widest px-2 py-0.5 rounded bg-[#EBE5D8] text-[#57534E] font-semibold border border-[#DCD5C6]">
                Tactile UX
              </span>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <span className="text-xs font-sans text-[#78716C]">
              Clean • Distraction-free • Organic
            </span>
          </div>
        </div>
      </header>

      {/* Main Content Layout */}
      <main className="max-w-5xl mx-auto px-6 py-12">
        {/* Intro Paper Banner */}
        <div className="mb-12 text-center max-w-2xl mx-auto">
          <p className="font-sans text-xs uppercase tracking-widest text-[#A8A29E] font-semibold mb-2">
            The Analog Mindset for Artificial Intelligence
          </p>
          <h1 className="text-4xl sm:text-5xl font-normal text-[#1C1917] mb-4 tracking-tight leading-tight">
            Quiet, Neat &amp; Thoughtful Paper Design
          </h1>
          <p className="text-[#57534E] text-base leading-relaxed font-sans max-w-xl mx-auto">
            Experience Nimmy’s memory, journal, and thought logs formatted like hand-pressed linen paper.
          </p>
        </div>

        {/* Note Writing Quill Card */}
        <div className="mb-14 bg-[#FFFDF9] border border-[#EBE6DC] rounded-xl shadow-sm p-6 sm:p-8 relative overflow-hidden">
          {/* Subtle Red Margin Line */}
          <div className="absolute left-10 top-0 bottom-0 w-px bg-red-400/25 pointer-events-none hidden sm:block" />

          <form onSubmit={handleAddNote} className="sm:pl-8">
            <div className="flex items-center justify-between mb-4">
              <div className="flex items-center gap-2">
                <Feather className="w-5 h-5 text-[#78716C]" />
                <h2 className="text-xl font-medium text-[#1C1917]">
                  Inscribe a Note
                </h2>
              </div>
              <div className="flex gap-2">
                {(["journal", "thought", "plan"] as const).map((cat) => (
                  <button
                    type="button"
                    key={cat}
                    onClick={() => setNewCategory(cat)}
                    className={`text-xs font-sans capitalize px-3 py-1 rounded-full border transition-all ${
                      newCategory === cat
                        ? "bg-[#292524] text-white border-[#292524]"
                        : "bg-white text-[#78716C] border-[#E7E5E4] hover:border-[#D6CEBF]"
                    }`}
                  >
                    {cat}
                  </button>
                ))}
              </div>
            </div>

            <input
              type="text"
              placeholder="Title of this page..."
              value={newTitle}
              onChange={(e) => setNewTitle(e.target.value)}
              className="w-full bg-transparent text-xl font-medium border-b border-[#E7E5E4] pb-2 mb-4 focus:outline-none focus:border-[#78716C] placeholder-[#A8A29E]"
            />

            <textarea
              placeholder="Let your thoughts flow onto the page..."
              rows={4}
              value={newContent}
              onChange={(e) => setNewContent(e.target.value)}
              className="w-full bg-transparent text-base text-[#292524] leading-relaxed resize-none focus:outline-none placeholder-[#A8A29E] mb-4"
            />

            <div className="flex justify-end">
              <button
                type="submit"
                className="font-sans text-sm font-semibold px-5 py-2.5 rounded-lg bg-[#292524] text-[#FDFBF7] hover:bg-[#1C1917] transition-all shadow-sm"
              >
                Seal &amp; Save
              </button>
            </div>
          </form>
        </div>

        {/* Filter and Search Bar */}
        <div className="flex flex-col sm:flex-row items-center justify-between gap-4 mb-8">
          <div className="flex items-center gap-2 w-full sm:w-auto overflow-x-auto pb-2 sm:pb-0">
            {["all", "journal", "thought", "plan"].map((tag) => (
              <button
                key={tag}
                onClick={() => setFilter(tag)}
                className={`text-xs font-sans uppercase tracking-wider px-3.5 py-1.5 rounded-lg font-medium transition-all ${
                  filter === tag
                    ? "bg-[#E6DFC F] text-[#1C1917] font-bold"
                    : "text-[#78716C] hover:text-[#1C1917]"
                }`}
              >
                {tag}
              </button>
            ))}
          </div>

          <div className="relative w-full sm:w-72">
            <Search className="w-4 h-4 text-[#A8A29E] absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              placeholder="Search parchment..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="w-full pl-9 pr-3 py-1.5 text-sm font-sans bg-white border border-[#E7E2D6] rounded-lg focus:outline-none focus:border-[#78716C] placeholder-[#A8A29E]"
            />
          </div>
        </div>

        {/* Notes Grid */}
        <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
          {filteredNotes.map((note) => (
            <div
              key={note.id}
              className="bg-[#FFFDF9] border border-[#EBE6DC] rounded-xl p-6 relative shadow-sm hover:shadow-md transition-shadow group overflow-hidden"
            >
              {/* Paper Corner Fold Accent */}
              <div className="absolute top-0 right-0 w-8 h-8 bg-[#EFE9DD] border-b border-l border-[#DCD5C6] rounded-bl-lg transform translate-x-1 -translate-y-1 shadow-xs" />

              <div className="flex items-center justify-between mb-3 pr-6">
                <span className="text-xs font-sans uppercase tracking-widest px-2.5 py-0.5 rounded-full bg-[#F4EFEA] text-[#78716C] border border-[#E5DFD4] font-semibold">
                  {note.category}
                </span>
                <span className="text-xs font-sans text-[#A8A29E]">
                  {note.date}
                </span>
              </div>

              <h3 className="text-xl font-medium text-[#1C1917] mb-2">
                {note.title}
              </h3>

              <p className="text-[#44403C] text-sm leading-relaxed whitespace-pre-line mb-6">
                {note.content}
              </p>

              <div className="flex items-center justify-between border-t border-[#F2ECE1] pt-4 font-sans text-xs text-[#78716C]">
                <div className="flex items-center gap-1.5 text-[#A8A29E]">
                  <Heart className="w-3.5 h-3.5 fill-red-400/20 text-red-500" />
                  <span>{note.likes} readers</span>
                </div>
                <button
                  onClick={() => handleDelete(note.id)}
                  className="opacity-0 group-hover:opacity-100 hover:text-red-600 transition-opacity p-1"
                  title="Remove"
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
            </div>
          ))}
        </div>
      </main>
    </div>
  );
}
