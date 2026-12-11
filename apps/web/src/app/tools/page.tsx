"use client";

import React, { useState } from "react";
import Link from "next/link";
import {
  Wand2,
  Languages,
  FileText,
  CheckSquare,
  Calendar,
  Mic,
  Loader2,
  CheckCircle2,
} from "lucide-react";
import {
  apiErrorMessage,
  summarizeText,
  parseTaskIntent,
  createTask,
  planDay,
  languageTutor,
  extractRecordingCandidates,
  type SummarizeResult,
  type TaskParseResult,
  type PlanDayResult,
  type LanguageTutorResult,
  type RecordingExtractResponse,
} from "@/lib/api";

type ActiveTool = "summarizer" | "task-parser" | "tutor" | "planner" | "recording";

export default function MagicToolsScreen() {
  const [activeTool, setActiveTool] = useState<ActiveTool>("summarizer");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [sumInput, setSumInput] = useState("");
  const [sumResult, setSumResult] = useState<SummarizeResult | null>(null);

  const [taskInput, setTaskInput] = useState("");
  const [taskParsed, setTaskParsed] = useState<TaskParseResult | null>(null);
  const [taskSavedMsg, setTaskSavedMsg] = useState<string | null>(null);

  const [tutorLang, setTutorLang] = useState("Japanese");
  const [tutorTopic, setTutorTopic] = useState("ordering coffee");
  const [tutorResult, setTutorResult] = useState<LanguageTutorResult | null>(null);

  const [planResult, setPlanResult] = useState<PlanDayResult | null>(null);

  const [recTranscript, setRecTranscript] = useState("");
  const [recResult, setRecResult] = useState<RecordingExtractResponse | null>(null);

  const runSummarize = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!sumInput.trim()) return;
    setBusy(true);
    setError(null);
    try {
      setSumResult(await summarizeText(sumInput));
    } catch (error: unknown) {
      setError(apiErrorMessage(error));
    } finally {
      setBusy(false);
    }
  };

  const runTaskParse = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!taskInput.trim()) return;
    setBusy(true);
    setError(null);
    setTaskSavedMsg(null);
    try {
      setTaskParsed(await parseTaskIntent(taskInput));
    } catch (error: unknown) {
      setError(apiErrorMessage(error));
    } finally {
      setBusy(false);
    }
  };

  const confirmParsedTask = async () => {
    if (!taskParsed) return;
    setBusy(true);
    try {
      await createTask({
        title: taskParsed.title,
        priority: taskParsed.priority,
        due_date: taskParsed.due_date,
      });
      setTaskSavedMsg("Task saved after your confirmation!");
    } catch (error: unknown) {
      setError(apiErrorMessage(error, "Saving is unconfirmed. Check your tasks before retrying."));
    } finally {
      setBusy(false);
    }
  };

  const runTutor = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      setTutorResult(await languageTutor(tutorLang, tutorTopic));
    } catch (error: unknown) {
      setError(apiErrorMessage(error));
    } finally {
      setBusy(false);
    }
  };

  const runPlanner = async () => {
    setBusy(true);
    setError(null);
    try {
      setPlanResult(await planDay());
    } catch (error: unknown) {
      setError(apiErrorMessage(error));
    } finally {
      setBusy(false);
    }
  };

  const runRecordingExtract = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!recTranscript.trim()) return;
    setBusy(true);
    setError(null);
    try {
      setRecResult(await extractRecordingCandidates(recTranscript, "Web Transcript"));
    } catch (error: unknown) {
      setError(apiErrorMessage(error));
    } finally {
      setBusy(false);
    }
  };

  const toolTabs: Array<{ id: ActiveTool; title: string; subtitle: string; icon: React.ReactNode }> = [
    { id: "summarizer", title: "Summarizer", subtitle: "Condense notes & transcripts", icon: <FileText className="w-5 h-5" /> },
    { id: "task-parser", title: "Task Parser", subtitle: "NL to structured priority task", icon: <CheckSquare className="w-5 h-5" /> },
    { id: "tutor", title: "Language Tutor", subtitle: "Japanese, French, Hindi, Hinglish", icon: <Languages className="w-5 h-5" /> },
    { id: "planner", title: "Day Planner", subtitle: "Build schedule from your DB", icon: <Calendar className="w-5 h-5" /> },
    { id: "recording", title: "Transcript Extractor", subtitle: "Extract reviewable candidates", icon: <Mic className="w-5 h-5" /> },
  ];

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <div className="fixed top-4 left-4 right-4 z-50 flex items-center justify-between pointer-events-none">
        <Link href="/" className="pointer-events-auto">
          <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold cursor-pointer">
            ← Back to Home
          </button>
        </Link>
        <div className="flex gap-2 pointer-events-auto">
          <Link href="/chat">
            <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold cursor-pointer">
              AI Chat
            </button>
          </Link>
          <Link href="/dashboard">
            <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold cursor-pointer">
              Dashboard
            </button>
          </Link>
        </div>
      </div>

      <div className="flex-1 max-w-5xl mx-auto w-full p-4 sm:p-6 lg:p-8 pt-16 space-y-6">
        <div className="flex flex-col items-center text-center">
          <div className="w-14 h-14 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-3">
            <Wand2 className="w-7 h-7 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple font-magical">
            Nimmy Magic Tools Workbench
          </h1>
          <p className="text-lavender/90 text-sm">
            Real AI Brain tools wired to your user-scoped backend
          </p>
        </div>

        <div className="grid grid-cols-2 sm:grid-cols-5 gap-3">
          {toolTabs.map((t) => (
            <button
              key={t.id}
              type="button"
              onClick={() => {
                setActiveTool(t.id);
                setError(null);
              }}
              className={`magical-card rounded-2xl p-4 text-left transition-all cursor-pointer ${
                activeTool === t.id
                  ? "border-2 border-magical-purple ring-2 ring-magical-purple/30"
                  : "opacity-85 hover:opacity-100"
              }`}
            >
              <div className="text-magical-purple mb-2">{t.icon}</div>
              <div className="text-sm font-bold text-midnight-purple">{t.title}</div>
              <div className="text-[11px] text-midnight-purple/70">{t.subtitle}</div>
            </button>
          ))}
        </div>

        {error && (
          <div className="p-3 rounded-xl bg-red-100 text-red-900 text-xs font-semibold">
            {error}
          </div>
        )}

        <div className="magical-card rounded-2xl p-6 text-midnight-purple space-y-4">
          {activeTool === "summarizer" && (
            <form onSubmit={runSummarize} className="space-y-3">
              <h2 className="text-lg font-bold">Text & Transcript Summarizer</h2>
              <textarea
                rows={4}
                value={sumInput}
                onChange={(e) => setSumInput(e.target.value)}
                placeholder="Paste meeting notes, articles, or transcript..."
                className="w-full p-3 rounded-xl border border-magical-purple/30 bg-white text-sm"
              />
              <button
                type="submit"
                disabled={busy}
                className="px-4 py-2 rounded-xl bg-magical-purple text-white text-xs font-bold cursor-pointer flex items-center gap-2"
              >
                {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
                Summarize
              </button>
              {sumResult && (
                <div className="p-4 rounded-xl bg-magical-purple/5 border border-magical-purple/20 space-y-2 text-sm">
                  <div className="font-bold">{sumResult.summary}</div>
                  <ul className="list-disc pl-5 space-y-1 text-xs">
                    {sumResult.key_points.map((pt, i) => (
                      <li key={i}>{pt}</li>
                    ))}
                  </ul>
                </div>
              )}
            </form>
          )}

          {activeTool === "task-parser" && (
            <div className="space-y-4">
              <form onSubmit={runTaskParse} className="space-y-3">
                <h2 className="text-lg font-bold">Natural Language Task Parser</h2>
                <input
                  type="text"
                  value={taskInput}
                  onChange={(e) => setTaskInput(e.target.value)}
                  placeholder="e.g., Urgent task banao deploy API kal shaam 5 baje"
                  className="w-full p-3 rounded-xl border border-magical-purple/30 bg-white text-sm"
                />
                <button
                  type="submit"
                  disabled={busy}
                  className="px-4 py-2 rounded-xl bg-magical-purple text-white text-xs font-bold cursor-pointer"
                >
                  Parse Task Proposal
                </button>
              </form>
              {taskParsed && (
                <div className="p-4 rounded-xl bg-magical-purple/5 border border-magical-purple/30 space-y-2 text-xs">
                  <div><strong>Title:</strong> {taskParsed.title}</div>
                  <div><strong>Priority:</strong> {taskParsed.priority.toUpperCase()}</div>
                  {taskParsed.due_date && <div><strong>Due:</strong> {taskParsed.due_date}</div>}
                  <button
                    type="button"
                    onClick={confirmParsedTask}
                    className="mt-2 px-3 py-1.5 rounded-lg bg-emerald-600 text-white font-bold cursor-pointer flex items-center gap-1"
                  >
                    <CheckCircle2 className="w-3.5 h-3.5" />
                    Confirm & Save Task
                  </button>
                  {taskSavedMsg && <div className="text-emerald-700 font-bold">{taskSavedMsg}</div>}
                </div>
              )}
            </div>
          )}

          {activeTool === "tutor" && (
            <form onSubmit={runTutor} className="space-y-3">
              <h2 className="text-lg font-bold">Multilingual Language Tutor</h2>
              <div className="flex flex-wrap gap-2">
                <select
                  value={tutorLang}
                  onChange={(e) => setTutorLang(e.target.value)}
                  className="p-2.5 rounded-xl border border-magical-purple/30 bg-white text-xs font-bold"
                >
                  <option>Japanese</option>
                  <option>French</option>
                  <option>Hindi</option>
                  <option>Hinglish</option>
                </select>
                <input
                  type="text"
                  value={tutorTopic}
                  onChange={(e) => setTutorTopic(e.target.value)}
                  placeholder="Topic or phrase (e.g., thank you, ordering coffee, help)"
                  className="flex-1 p-2.5 rounded-xl border border-magical-purple/30 bg-white text-xs"
                />
                <button
                  type="submit"
                  disabled={busy}
                  className="px-4 py-2 rounded-xl bg-magical-purple text-white text-xs font-bold cursor-pointer"
                >
                  Practice
                </button>
              </div>
              {tutorResult && (
                <div className="p-4 rounded-xl bg-magical-purple/5 border border-magical-purple/20 space-y-1.5 text-xs">
                  <div className="text-base font-bold">{tutorResult.phrase_native}</div>
                  <div className="font-mono text-magical-purple">{tutorResult.phrase_phonetic}</div>
                  <div><strong>Meaning:</strong> {tutorResult.translation}</div>
                  <div><strong>Grammar:</strong> {tutorResult.grammar_note}</div>
                  <div><strong>Tip:</strong> {tutorResult.practice_tip}</div>
                </div>
              )}
            </form>
          )}

          {activeTool === "planner" && (
            <div className="space-y-3">
              <h2 className="text-lg font-bold">Autonomous Day Planner</h2>
              <p className="text-xs text-midnight-purple/75">
                Generates a prioritized schedule directly from your persisted tasks, reminders, and events.
              </p>
              <button
                type="button"
                onClick={runPlanner}
                disabled={busy}
                className="px-4 py-2 rounded-xl bg-magical-purple text-white text-xs font-bold cursor-pointer"
              >
                Generate Today&apos;s Plan
              </button>
              {planResult && (
                <div className="p-4 rounded-xl bg-magical-purple/5 border border-magical-purple/20 space-y-2 text-xs">
                  <div className="font-bold">{planResult.summary}</div>
                  {planResult.blocks.map((b, i) => (
                    <div key={i} className="flex items-center justify-between p-2 rounded bg-white border border-magical-purple/15">
                      <span className="font-mono font-bold">{b.time}</span>
                      <span>{b.title}</span>
                      <span className="uppercase text-[10px] text-magical-purple">{b.type}</span>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}

          {activeTool === "recording" && (
            <form onSubmit={runRecordingExtract} className="space-y-3">
              <h2 className="text-lg font-bold">Recording Transcript Candidate Extractor</h2>
              <p className="text-xs text-midnight-purple/75">
                Extracts decisions, tasks, deadlines, follow-ups, and ideas with temporary 7-day retention.
                Nothing is saved permanently without confirmation.
              </p>
              <textarea
                rows={4}
                value={recTranscript}
                onChange={(e) => setRecTranscript(e.target.value)}
                placeholder="Paste a meeting or voice recording transcript..."
                className="w-full p-3 rounded-xl border border-magical-purple/30 bg-white text-sm"
              />
              <button
                type="submit"
                disabled={busy}
                className="px-4 py-2 rounded-xl bg-magical-purple text-white text-xs font-bold cursor-pointer"
              >
                Extract Review Candidates
              </button>
              {recResult && (
                <div className="p-4 rounded-xl bg-magical-purple/5 border border-magical-purple/20 space-y-2 text-xs">
                  <div className="font-bold">{recResult.summary}</div>
                  {recResult.expires_at && (
                    <div className="font-mono text-[11px] text-amber-800">
                      Retention: {recResult.retention_status} • Expires: {new Date(recResult.expires_at).toLocaleString()}
                    </div>
                  )}
                  {recResult.candidates.map((c, i) => (
                    <div key={i} className="p-2.5 rounded bg-white border border-magical-purple/15">
                      <span className="uppercase font-bold text-magical-purple">[{c.category}]</span>{" "}
                      {c.content}
                    </div>
                  ))}
                </div>
              )}
            </form>
          )}
        </div>
      </div>
    </div>
  );
}
