"use client";

import React, { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { ArrowLeft, Feather, RefreshCw, Search } from "lucide-react";
import { apiErrorMessage, cancelToolProposal, checkToolProposalOutcome, type NoteItem } from "@/lib/api";
import {
  fetchPaperNotes,
  preparePaperNote,
  saveReviewedPaperNote,
  type NoteReview,
} from "@/lib/paperNotes";

export default function PaperUIPage() {
  const [notes, setNotes] = useState<NoteItem[]>([]);
  const [newTitle, setNewTitle] = useState("");
  const [newContent, setNewContent] = useState("");
  const [search, setSearch] = useState("");
  const [review, setReview] = useState<NoteReview | null>(null);
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [cancelUnconfirmed, setCancelUnconfirmed] = useState(false);
  const busyRef = useRef(false);
  const loadVersionRef = useRef(0);

  useEffect(() => {
    const version = ++loadVersionRef.current;
    void fetchPaperNotes().then((saved) => {
      if (version === loadVersionRef.current) setNotes(saved);
    }).catch((error: unknown) => {
      if (version === loadVersionRef.current) setLoadError(apiErrorMessage(error, "Notes could not be loaded. Retry when the service is available."));
    }).finally(() => {
      if (version === loadVersionRef.current) setLoading(false);
    });
    return () => { loadVersionRef.current += 1; };
  }, []);

  const reloadNotes = async () => {
    const version = ++loadVersionRef.current;
    setLoading(true);
    setLoadError(null);
    try {
      const saved = await fetchPaperNotes();
      if (version === loadVersionRef.current) setNotes(saved);
    } catch (error: unknown) {
      if (version === loadVersionRef.current) setLoadError(apiErrorMessage(error, "Notes could not be reloaded. Your existing list is still shown."));
    } finally {
      if (version === loadVersionRef.current) setLoading(false);
    }
  };

  const beginOperation = () => {
    if (busyRef.current) return false;
    busyRef.current = true;
    setBusy(true);
    setSaveError(null);
    setNotice(null);
    return true;
  };

  const finishOperation = () => {
    busyRef.current = false;
    setBusy(false);
  };

  const handleReview = async (event: React.FormEvent) => {
    event.preventDefault();
    if (review || !beginOperation()) return;
    try {
      setReview(await preparePaperNote({ title: newTitle, content: newContent }));
      setCancelUnconfirmed(false);
    } catch (error: unknown) {
      setSaveError(apiErrorMessage(error, "A note review could not be prepared. Your draft is still here."));
    } finally {
      finishOperation();
    }
  };

  const handleConfirm = async () => {
    if (!review || cancelUnconfirmed || !beginOperation()) return;
    try {
      // Keep the same review and approval nonce after an uncertain result.
      const result = await saveReviewedPaperNote(review);
      if (!result.success) {
        setSaveError(`Saving is unconfirmed. ${result.message}`);
        return;
      }
      setNewTitle("");
      setNewContent("");
      setReview(null);
      setNotice("Note saved by your Nimmy service.");
      await reloadNotes();
    } catch (error: unknown) {
      setSaveError(apiErrorMessage(error, "Saving is unconfirmed. Your draft and review are still here; check saved notes before retrying."));
    } finally {
      finishOperation();
    }
  };

  const handleCancelReview = async () => {
    if (!review || !beginOperation()) return;
    try {
      const result = await cancelToolProposal({
        request_id: review.proposal.request_id,
        tool_name: "create_note",
        reason: "user_returned_to_note_draft",
      });
      if (!result.synced) {
        setCancelUnconfirmed(true);
        setSaveError(result.message);
        return;
      }
      setReview(null);
      setCancelUnconfirmed(false);
      setNotice("Review cancelled. Your draft is still here to edit.");
    } finally {
      finishOperation();
    }
  };

  const handleCheckReview = async () => {
    if (!review || !beginOperation()) return;
    try {
      const outcome = await checkToolProposalOutcome(review.proposal);
      if (outcome.state === "executed" && typeof outcome.result?.record_id === "string" && outcome.result.record_id.trim()) {
        setNewTitle("");
        setNewContent("");
        setReview(null);
        setCancelUnconfirmed(false);
        setNotice("The server confirms this note was saved.");
        await reloadNotes();
      } else if (outcome.state === "cancelled" || outcome.state === "failed") {
        setReview(null);
        setCancelUnconfirmed(false);
        setNotice(outcome.state === "cancelled" ? "Review cancelled. Your draft is still here to edit." : null);
        if (outcome.state === "failed") setSaveError(`${outcome.message} Your draft is still here.`);
      } else {
        setSaveError(outcome.state === "executed" ? "The saved note could not be identified. Reload saved notes before starting another review." : outcome.message);
      }
    } finally {
      finishOperation();
    }
  };

  const query = search.trim().toLowerCase();
  const filteredNotes = notes.filter((note) => `${note.title} ${note.content}`.toLowerCase().includes(query));

  return (
    <div className="min-h-screen bg-[#F7F4EE] text-[#1C1917] font-serif selection:bg-[#E8E2D2] selection:text-[#1C1917]">
      <header className="border-b border-[#E7E2D6] bg-[#FAF8F5]/90 sticky top-0 z-40 backdrop-blur-md">
        <div className="max-w-5xl mx-auto px-6 py-4 flex flex-wrap items-center justify-between gap-3">
          <Link href="/" className="inline-flex min-h-11 items-center gap-2 text-sm font-sans font-medium text-[#57534E] hover:text-[#1C1917]">
            <ArrowLeft className="w-4 h-4" />
            Back to Console
          </Link>
          <span className="font-bold text-lg tracking-tight">Nimmy Paper Edition</span>
        </div>
      </header>

      <main className="max-w-5xl mx-auto px-6 py-10">
        <div className="mb-8 text-center max-w-2xl mx-auto">
          <h1 className="text-3xl sm:text-4xl font-normal mb-4 tracking-tight">Your saved notes</h1>
          <p className="text-[#57534E] text-base leading-relaxed font-sans">
            Notes load from your configured Nimmy service. Review your words before saving them.
          </p>
          <p className="mt-3 text-sm text-[#57534E] font-sans">
            Saving requires the full backend and an authenticated owner session. Web sign-in is not connected in this build.
          </p>
        </div>

        <section className="mb-10 bg-[#FFFDF9] border border-[#EBE6DC] rounded-xl shadow-sm p-6 sm:p-8">
          <form onSubmit={handleReview}>
            <h2 className="text-xl font-medium flex items-center gap-2 mb-5"><Feather className="w-5 h-5" />Write a note</h2>
            <label htmlFor="note-title" className="block text-sm font-sans font-medium mb-2">Title</label>
            <input id="note-title" value={newTitle} onChange={(event) => setNewTitle(event.target.value)} disabled={busy || Boolean(review)}
              placeholder="Untitled Note" className="w-full min-h-11 bg-transparent text-xl border-b border-[#D6CEBF] pb-2 mb-4 focus:outline-none focus:border-[#57534E] disabled:opacity-75" />
            <label htmlFor="note-content" className="block text-sm font-sans font-medium mb-2">Note</label>
            <textarea id="note-content" value={newContent} onChange={(event) => setNewContent(event.target.value)} disabled={busy || Boolean(review)} rows={5}
              placeholder="Write what you want to keep…" className="w-full bg-transparent text-base leading-relaxed resize-y border border-[#D6CEBF] rounded-lg p-3 mb-4 focus:outline-none focus:border-[#57534E] disabled:opacity-75" />
            {!review && <button type="submit" disabled={busy || !newContent.trim()} className="min-h-11 font-sans text-sm font-semibold px-5 py-2.5 rounded-lg bg-[#292524] text-white disabled:opacity-50">
              {busy ? "Preparing review…" : "Review note"}
            </button>}
            <p className="mt-3 text-sm font-sans text-[#57534E]">Unsaved drafts stay on this page. Keep it open until saving is confirmed.</p>
          </form>

          {review && <section aria-label="Note review" className="mt-6 border-t border-[#D6CEBF] pt-5">
            <h3 className="text-lg font-semibold mb-3">Review this exact note</h3>
            <p className="font-semibold break-words">{review.draft.title}</p>
            <p className="mt-2 whitespace-pre-wrap break-words leading-relaxed">{review.draft.content}</p>
            <div className="flex flex-wrap gap-3 mt-5 font-sans">
              <button type="button" onClick={() => void handleConfirm()} disabled={busy || cancelUnconfirmed} className="min-h-11 px-5 py-2.5 rounded-lg bg-[#292524] text-white text-sm font-semibold disabled:opacity-50">Confirm &amp; save</button>
              <button type="button" onClick={() => void handleCancelReview()} disabled={busy} className="min-h-11 px-5 py-2.5 rounded-lg border border-[#78716C] text-sm font-semibold disabled:opacity-50">{cancelUnconfirmed ? "Retry cancellation" : "Cancel review & edit draft"}</button>
              <button type="button" onClick={() => void handleCheckReview()} disabled={busy} className="min-h-11 px-5 py-2.5 rounded-lg border border-[#78716C] text-sm font-semibold disabled:opacity-50">Check saved status</button>
            </div>
            {busy && <p role="status" className="mt-3 font-sans text-sm">Waiting for the service to confirm…</p>}
          </section>}
          {saveError && <p role="alert" className="mt-4 font-sans text-sm text-red-800">{saveError}</p>}
          {notice && <p role="status" className="mt-4 font-sans text-sm text-[#375445]">{notice}</p>}
        </section>

        <section aria-label="Saved notes">
          <div className="flex flex-wrap items-end justify-between gap-4 mb-5 font-sans">
            <label className="block flex-1 min-w-0 max-w-md">
              <span className="block text-sm font-medium mb-2">Search saved notes</span>
              <span className="relative block">
                <Search className="w-4 h-4 text-[#57534E] absolute left-3 top-1/2 -translate-y-1/2" />
                <input value={search} onChange={(event) => setSearch(event.target.value)} className="w-full min-h-11 pl-9 pr-3 py-2 text-sm bg-white border border-[#D6CEBF] rounded-lg" />
              </span>
            </label>
            <button type="button" disabled={loading || busy} onClick={() => void reloadNotes()} className="min-h-11 inline-flex items-center gap-2 px-4 py-2 rounded-lg border border-[#78716C] text-sm disabled:opacity-50"><RefreshCw className="w-4 h-4" />Reload notes</button>
          </div>
          {loadError && <p role="alert" className="mb-5 font-sans text-sm text-red-800">{loadError}</p>}
          {loading && <p role="status" className="mb-5 font-sans text-sm">Loading saved notes…</p>}
          {!loading && !loadError && filteredNotes.length === 0 && <p className="p-6 bg-[#FFFDF9] rounded-xl border border-[#EBE6DC]">{query ? "No saved notes match this search." : "No saved notes yet. Write your first note above."}</p>}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            {filteredNotes.map((note) => <article key={note.id} className="bg-[#FFFDF9] border border-[#EBE6DC] rounded-xl p-6 shadow-sm">
              <h3 className="text-xl font-medium mb-3 break-words">{note.title || "Untitled Note"}</h3>
              <p className="text-[#44403C] text-sm leading-relaxed whitespace-pre-wrap break-words mb-5">{note.content}</p>
              <p className="border-t border-[#EBE6DC] pt-3 font-sans text-xs text-[#57534E]">Saved {new Date(note.created_at).toLocaleString()}</p>
            </article>)}
          </div>
        </section>
      </main>
    </div>
  );
}
