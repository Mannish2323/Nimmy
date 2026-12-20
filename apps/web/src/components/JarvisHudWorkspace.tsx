"use client";

import React, { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import Link from "next/link";
import {
  Activity,
  AlertCircle,
  BatteryCharging,
  Brain,
  CheckCircle2,
  Circle,
  Clock,
  Mic,
  MicOff,
  Plus,
  RefreshCw,
  Search,
  Send,
  ShieldCheck,
  Sliders,
  Terminal,
  ThumbsDown,
  ThumbsUp,
  Trash2,
  Volume2,
  VolumeX,
  Workflow,
  XCircle,
  Zap,
} from "lucide-react";
import AudioVisualizerHUD from "@/components/AudioVisualizerHUD";
import AutomationsHudPanel from "@/components/AutomationsHudPanel";
import NimmyOrb3D from "@/components/NimmyOrb3D";
import type { PurpleCompanionViewHandle } from "@/components/PurpleCompanionView";
import type { OrbState } from "@/lib/orbState";
import { DEFAULT_HYDRO_STUDIO_CONFIG, readHydroStudioConfig, subscribeHydroStudioConfig, writeHydroStudioConfig } from "@/lib/hydroStudioConfig";
import { NimmyFeedbackModal } from "@/components/NimmyFeedbackModal";
import {
  ApiRequestError,
  apiErrorMessage,
  brainStatusLabel,
  cancelToolProposal,
  checkToolProposalOutcome,
  createMemory,
  createTask,
  deleteMemory,
  deleteTask,
  executeToolProposal,
  fetchAgenda,
  fetchAuditLogs,
  fetchAutomations,
  fetchBrainTelemetry,
  fetchMemories,
  fetchTasks,
  fetchTimeline,
  fetchTraces,
  fetchVoiceStatus,
  sendChatMessage,
  submitFeedback,
  updateTask,
  type AuditLogItem,
  type AutomationRule,
  type BrainTelemetry,
  type CalendarEventItem,
  type MemoryNode,
  type ReminderItem,
  type TaskItem,
  type ToolProposal,
  type TraceRecord,
  type VoiceStatusInfo,
  type WhatHappenedResponse,
} from "@/lib/api";
import {
  applyHudThemeToDocument,
  computeHudPalette,
  DEFAULT_HUD_HUE,
  HUD_THEME_PRESETS,
  persistPowerSave,
  persistVisualizerMode,
  readStoredHudHue,
  readStoredPowerSave,
  readStoredVisualizerMode,
  type VisualizerMode,
} from "@/lib/hudTheme";

type DataCenterTab = "tasks" | "memory" | "schedule" | "skills" | "traces" | "controls";
type MobileSection = "orb" | "chat" | "data" | "status" | "audio";

interface ConsoleMessage {
  id: string;
  sender: "user" | "nimmy";
  text: string;
  timestamp: string;
  proposals?: ToolProposal[];
}

interface SpeechRecognitionInstance {
  lang: string;
  interimResults: boolean;
  continuous: boolean;
  onresult: ((event: { results: ArrayLike<{ isFinal?: boolean; 0: { transcript: string } }> }) => void) | null;
  onerror: (() => void) | null;
  onend: (() => void) | null;
  start: () => void;
  stop: () => void;
}

type SpeechRecognitionCtor = new () => SpeechRecognitionInstance;
const getCompanionServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

export default function JarvisHudWorkspace() {
  const [dataTab, setDataTab] = useState<DataCenterTab>("controls");
  const [mobileSection, setMobileSection] = useState<MobileSection>("orb");
  const [orbState, setOrbState] = useState<OrbState>("idle");
  const [clockText, setClockText] = useState<string>("--:--:--");

  // Controls & Sliders (openclaw-jarvis-ui style)
  const [hudHue, setHudHue] = useState<number>(DEFAULT_HUD_HUE);
  const [powerSave, setPowerSave] = useState<boolean>(false);
  const [visualizerMode, setVisualizerMode] = useState<VisualizerMode>("spectrum");
  const companionConfig = useSyncExternalStore(subscribeHydroStudioConfig, readHydroStudioConfig, getCompanionServerSnapshot);
  const companionRef = useRef<PurpleCompanionViewHandle>(null);
  const [sensitivity, setSensitivity] = useState<number>(1.0);

  // Voice & Audio
  const [micActive, setMicActive] = useState<boolean>(false);
  const [ttsEnabled, setTtsEnabled] = useState<boolean>(false);
  const [audioLevel, setAudioLevel] = useState<number>(0.18);
  const [freqBins, setFreqBins] = useState<Uint8Array | null>(null);
  const [voiceError, setVoiceError] = useState<string | null>(null);

  const audioCtxRef = useRef<AudioContext | null>(null);
  const micStreamRef = useRef<MediaStream | null>(null);
  const audioRafRef = useRef<number>(0);
  const recognitionRef = useRef<SpeechRecognitionInstance | null>(null);
  const messagesEndRef = useRef<HTMLDivElement>(null);
  const proposalRequestsRef = useRef(new Set<string>());

  // Backend Data
  const [backendOnline, setBackendOnline] = useState<boolean>(false);
  const [telemetry, setTelemetry] = useState<BrainTelemetry | null>(null);
  const [voiceStatus, setVoiceStatus] = useState<VoiceStatusInfo | null>(null);
  const [inputPrompt, setInputPrompt] = useState("");
  const [isProcessing, setIsProcessing] = useState(false);

  const [feedbackModalOpen, setFeedbackModalOpen] = useState(false);
  const [targetMessage, setTargetMessage] = useState<{ id: string; text: string }>({
    id: "",
    text: "",
  });
  const [likedMessages, setLikedMessages] = useState<Record<string, boolean>>({});
  const [proposalStates, setProposalStates] = useState<
    Record<string, { state: "pending" | "working" | "executed" | "cancelled" | "error" | "cancel_unconfirmed"; note?: string }>
  >({});

  const [messages, setMessages] = useState<ConsoleMessage[]>([
    {
      id: "nimmy-init",
      sender: "nimmy",
      text: "NIMMY CONSOLE READY. Backend access is checked separately; type or speak a command when your service is connected.",
      timestamp: "--:--",
    },
  ]);

  const [tasks, setTasks] = useState<TaskItem[]>([]);
  const [memories, setMemories] = useState<MemoryNode[]>([]);
  const [memoryQuery, setMemoryQuery] = useState("");
  const [reminders, setReminders] = useState<ReminderItem[]>([]);
  const [events, setEvents] = useState<CalendarEventItem[]>([]);
  const [audits, setAudits] = useState<AuditLogItem[]>([]);
  const [automations, setAutomations] = useState<AutomationRule[]>([]);
  const [traces, setTraces] = useState<TraceRecord[]>([]);
  const [traceQuery, setTraceQuery] = useState("");
  const [timeline, setTimeline] = useState<WhatHappenedResponse | null>(null);

  const [newTaskTitle, setNewTaskTitle] = useState("");
  const [newTaskPriority, setNewTaskPriority] = useState<TaskItem["priority"]>("medium");
  const [newMemoryText, setNewMemoryText] = useState("");
  const [newMemoryCategory, setNewMemoryCategory] = useState("preference");

  const palette = computeHudPalette(hudHue);

  const loadHudData = useCallback(
    async (memSearch: string = memoryQuery, trSearch: string = traceQuery) => {
      const tel = await fetchBrainTelemetry();
      setTelemetry(tel);
      const online = tel.status === "operational";
      setBackendOnline(online);
      if (!online) return;

      try {
        const [tList, mList, agenda, auditList, tl, autoList, trList, vStatus] = await Promise.all([
          fetchTasks(),
          fetchMemories(memSearch || undefined),
          fetchAgenda(),
          fetchAuditLogs(25),
          fetchTimeline("today"),
          fetchAutomations().catch(() => []),
          fetchTraces(trSearch, 25).catch(() => ({ traces: [], count: 0 })),
          fetchVoiceStatus(),
        ]);
        setTasks(tList);
        setMemories(mList);
        setReminders(agenda.reminders);
        setEvents(agenda.calendar_events);
        setAudits(auditList);
        setTimeline(tl);
        setAutomations(autoList);
        setTraces(trList.traces);
        setVoiceStatus(vStatus);
      } catch (error: unknown) {
        // A failed refresh must not overwrite a confirmed action outcome.
        setBackendOnline(false);
        setTelemetry({
          ...tel,
          status: error instanceof ApiRequestError ? error.code : "request_failed",
          error_message: apiErrorMessage(error, "Saved data could not be refreshed. Retry loading the workspace."),
        });
      }
    },
    [memoryQuery, traceQuery]
  );

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages]);

  // Hydrate theme & clock
  useEffect(() => {
    const raf = requestAnimationFrame(() => {
      const storedHue = readStoredHudHue();
      const storedPower = readStoredPowerSave();
      const storedViz = readStoredVisualizerMode();
      setHudHue(storedHue);
      setPowerSave(storedPower);
      setVisualizerMode(storedViz === "off" ? "spectrum" : storedViz);
      applyHudThemeToDocument(storedHue);
      persistPowerSave(storedPower);
      setClockText(new Date().toLocaleTimeString([], { hour12: false }));
    });
    const timer = setInterval(() => {
      setClockText(new Date().toLocaleTimeString([], { hour12: false }));
    }, 1000);
    return () => {
      cancelAnimationFrame(raf);
      clearInterval(timer);
    };
  }, []);

  useEffect(() => {
    let active = true;
    (async () => {
      try {
        if (active) await loadHudData("", "");
      } catch {
        if (active) setBackendOnline(false);
      }
    })();
    return () => {
      active = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const stopMicCapture = useCallback(() => {
    cancelAnimationFrame(audioRafRef.current);
    try {
      recognitionRef.current?.stop();
    } catch {}
    recognitionRef.current = null;
    micStreamRef.current?.getTracks().forEach((t) => t.stop());
    micStreamRef.current = null;
    if (audioCtxRef.current && audioCtxRef.current.state !== "closed") {
      audioCtxRef.current.close().catch(() => {});
    }
    audioCtxRef.current = null;
    setMicActive(false);
    setFreqBins(null);
    setAudioLevel(0.18);
    setOrbState((prev) => (prev === "listening" ? "idle" : prev));
  }, []);

  useEffect(() => () => stopMicCapture(), [stopMicCapture]);

  const handleToggleMic = async () => {
    setVoiceError(null);
    if (micActive) {
      stopMicCapture();
      return;
    }
    if (typeof window === "undefined" || !navigator.mediaDevices?.getUserMedia) {
      setVoiceError("Browser microphone API unavailable.");
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      micStreamRef.current = stream;
      const AudioCtx =
        window.AudioContext ||
        (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      const ctx = new AudioCtx();
      audioCtxRef.current = ctx;
      const src = ctx.createMediaStreamSource(stream);
      const analyser = ctx.createAnalyser();
      analyser.fftSize = 256;
      src.connect(analyser);

      const bins = new Uint8Array(analyser.frequencyBinCount);
      setMicActive(true);
      setOrbState("listening");

      const sampleLoop = () => {
        analyser.getByteFrequencyData(bins);
        let sum = 0;
        for (let i = 0; i < bins.length; i++) sum += bins[i];
        const normalized = Math.min(1, (sum / (bins.length * 140)) * sensitivity);
        setAudioLevel(Math.max(0.15, normalized));
        setFreqBins(new Uint8Array(bins));
        audioRafRef.current = requestAnimationFrame(sampleLoop);
      };
      audioRafRef.current = requestAnimationFrame(sampleLoop);

      const win = window as unknown as {
        SpeechRecognition?: SpeechRecognitionCtor;
        webkitSpeechRecognition?: SpeechRecognitionCtor;
      };
      const Recognition = win.SpeechRecognition || win.webkitSpeechRecognition;
      if (Recognition) {
        const rec = new Recognition();
        rec.lang = "en-IN";
        rec.interimResults = true;
        rec.continuous = false;
        rec.onresult = (ev) => {
          const last = ev.results[ev.results.length - 1];
          if (last && last[0]?.transcript) setInputPrompt(last[0].transcript);
        };
        rec.onerror = () => {};
        rec.onend = () => {};
        rec.start();
        recognitionRef.current = rec;
      }
    } catch {
      setVoiceError("Mic permission denied. Text commands remain active.");
      stopMicCapture();
    }
  };

  const speakIfEnabled = useCallback(
    (text: string) => {
      if (!ttsEnabled || typeof window === "undefined" || !("speechSynthesis" in window)) {
        setTimeout(() => setOrbState("idle"), 1500);
        return;
      }
      window.speechSynthesis.cancel();
      const utter = new SpeechSynthesisUtterance(text);
      utter.rate = 0.96;
      utter.onend = () => setOrbState("idle");
      utter.onerror = () => setOrbState("idle");
      window.speechSynthesis.speak(utter);
    },
    [ttsEnabled]
  );

  const handleSelectHue = (hue: number) => {
    setHudHue(hue);
    applyHudThemeToDocument(hue);
  };

  const handleTogglePowerSave = () => {
    const next = !powerSave;
    setPowerSave(next);
    persistPowerSave(next);
  };

  const handleSelectVisualizer = (mode: VisualizerMode) => {
    setVisualizerMode(mode);
    persistVisualizerMode(mode);
  };

  const handleResetHud = () => {
    handleSelectHue(DEFAULT_HUD_HUE);
    writeHydroStudioConfig({ sleepMode: false });
    companionRef.current?.resetView();
    setSensitivity(1.0);
    if (powerSave) handleTogglePowerSave();
  };

  const handleSendMessage = async (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    if (!inputPrompt.trim() || isProcessing) return;

    const userText = inputPrompt.trim();
    setInputPrompt("");
    const userMsg: ConsoleMessage = {
      id: `user-${Date.now()}`,
      sender: "user",
      text: userText,
      timestamp: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
    };

    const nextMessages = [...messages, userMsg];
    setMessages(nextMessages);
    setIsProcessing(true);
    setOrbState("thinking");

    try {
      const historyPayload = nextMessages.slice(-10).map((m) => ({
        role: (m.sender === "user" ? "user" : "assistant") as "user" | "assistant",
        content: m.text,
      }));
      const response = await sendChatMessage(historyPayload, "web-hud");
      setOrbState("speaking");

      const proposals = response.tool_proposals || [];
      if (proposals.length > 0) {
        setProposalStates((prev) => {
          const next = { ...prev };
          for (const p of proposals) next[p.request_id] = { state: "pending" };
          return next;
        });
      }

      setMessages((prev) => [
        ...prev,
        {
          id: `nimmy-${Date.now()}`,
          sender: "nimmy",
          text: response.reply,
          timestamp: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
          proposals,
        },
      ]);
      if (response.offline) setBackendOnline(false);
      speakIfEnabled(response.reply);
      loadHudData().catch(() => {});
    } catch {
      setMessages((prev) => [
        ...prev,
        {
          id: `nimmy-err-${Date.now()}`,
          sender: "nimmy",
          text: "AI Brain unreachable. Nothing was modified.",
          timestamp: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
        },
      ]);
      setOrbState("idle");
    } finally {
      setIsProcessing(false);
    }
  };

  const handleConfirmProposal = async (prop: ToolProposal) => {
    if (proposalRequestsRef.current.has(prop.request_id)) return;
    proposalRequestsRef.current.add(prop.request_id);
    setProposalStates((prev) => ({ ...prev, [prop.request_id]: { state: "working", note: "Submitting the reviewed action…" } }));
    try {
      const res = await executeToolProposal({
        request_id: prop.request_id,
        tool_name: prop.tool_name,
        arguments: prop.arguments,
        arguments_hash: prop.arguments_hash,
        confirmed: true,
      });
      setProposalStates((prev) => ({
        ...prev,
        [prop.request_id]: { state: res.success ? "executed" : "error", note: res.message },
      }));
      await loadHudData();
    } catch (err: unknown) {
      setProposalStates((prev) => ({
        ...prev,
        [prop.request_id]: {
          state: "error",
          note: err instanceof Error ? err.message : "Execution failed.",
        },
      }));
    } finally {
      proposalRequestsRef.current.delete(prop.request_id);
    }
  };

  const handleCancelProposal = async (prop: ToolProposal) => {
    if (proposalRequestsRef.current.has(prop.request_id)) return;
    proposalRequestsRef.current.add(prop.request_id);
    setProposalStates((prev) => ({ ...prev, [prop.request_id]: { state: "working", note: "Waiting for cancellation confirmation…" } }));
    try {
      const result = await cancelToolProposal({
        request_id: prop.request_id,
        tool_name: prop.tool_name,
        reason: "user_cancelled_in_hud",
      });
      setProposalStates((prev) => ({
        ...prev,
        [prop.request_id]: { state: result.synced ? "cancelled" : "cancel_unconfirmed", note: result.message },
      }));
      if (result.synced) await loadHudData();
    } finally {
      proposalRequestsRef.current.delete(prop.request_id);
    }
  };

  const handleCheckProposal = async (prop: ToolProposal) => {
    if (proposalRequestsRef.current.has(prop.request_id)) return;
    proposalRequestsRef.current.add(prop.request_id);
    setProposalStates((prev) => ({ ...prev, [prop.request_id]: { state: "working", note: "Checking this review's saved status…" } }));
    try {
      const outcome = await checkToolProposalOutcome(prop);
      setProposalStates((prev) => ({
        ...prev,
        [prop.request_id]: {
          state: outcome.state === "executed" || outcome.state === "cancelled" ? outcome.state : outcome.state === "failed" ? "error" : "cancel_unconfirmed",
          note: outcome.message,
        },
      }));
      if (outcome.state === "executed") await loadHudData();
    } finally {
      proposalRequestsRef.current.delete(prop.request_id);
    }
  };

  const handleAddNewTask = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newTaskTitle.trim()) return;
    try {
      await createTask({ title: newTaskTitle.trim(), priority: newTaskPriority });
      setNewTaskTitle("");
      await loadHudData();
    } catch {}
  };

  const handleToggleTask = async (task: TaskItem) => {
    try {
      await updateTask(task.id, { status: task.status === "done" ? "todo" : "done" });
      await loadHudData();
    } catch {}
  };

  const handleDeleteTask = async (taskId: string) => {
    try {
      await deleteTask(taskId);
      await loadHudData();
    } catch {}
  };

  const handleAddMemory = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newMemoryText.trim()) return;
    try {
      await createMemory({ category: newMemoryCategory, content: newMemoryText.trim() });
      setNewMemoryText("");
      await loadHudData();
    } catch {}
  };

  const handleDeleteMemory = async (id: string) => {
    try {
      await deleteMemory(id);
      await loadHudData();
    } catch {}
  };

  const vizActive = micActive || orbState === "speaking" || orbState === "thinking";
  const pendingTasks = tasks.filter((t) => t.status !== "done").length;
  const backendLabel = brainStatusLabel(telemetry?.status);

  return (
    <div className="relative min-h-screen lg:h-screen w-full overflow-x-hidden lg:overflow-hidden hud-grid-bg text-slate-100">
      {/* Subtle Hue-Tinted Cosmic Radial Backdrop */}
      <div
        aria-hidden="true"
        className="pointer-events-none fixed inset-0 z-0"
        style={{
          background: `radial-gradient(circle at 50% 48%, rgba(${palette.primaryRgb}, 0.16) 0%, rgba(6, 10, 20, 0.92) 55%, #04070f 100%)`,
        }}
      />

      {/* MOBILE COMPACT TOP STATUS BAR (matches openclaw-jarvis-ui mobile.png) */}
      <div className="lg:hidden relative z-30 mx-3 mt-2 hud-panel rounded-xl px-3 py-2 flex items-center justify-between gap-2 font-hud-mono text-[11px]">
        <div className="flex items-center gap-2 min-w-0">
          <span className="text-white tracking-wider">SYSTEM STATUS</span>
          <span
            className={`w-2 h-2 rounded-full shrink-0 ${
              backendOnline ? "bg-emerald-400" : "bg-amber-400"
            }`}
          />
          <span className="text-slate-400 truncate">
            {backendLabel} • T:{pendingTasks} • M:{memories.length}
          </span>
        </div>
        <div className="flex items-center gap-2 shrink-0">
          <span className="hud-accent-text">{clockText}</span>
          <button
            type="button"
            onClick={() => loadHudData()}
            aria-label="Sync AI Brain"
            className="hud-accent-text hover:text-white cursor-pointer"
          >
            <RefreshCw className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* CENTER STAGE: 3D Holographic Wireframe Orb + Concentric Ring */}
      <div
        className={`${
          mobileSection === "orb" ? "flex" : "hidden lg:flex"
        } relative lg:absolute lg:inset-0 z-10 flex-col items-center justify-center pt-2 pb-1 lg:py-0 pointer-events-none`}
      >
        <div className="relative w-[220px] h-[220px] sm:w-[300px] sm:h-[300px] lg:w-[390px] lg:h-[390px] flex items-center justify-center pointer-events-auto">
          <div className="absolute inset-0 pointer-events-none">
            <AudioVisualizerHUD
              mode="ring"
              active={vizActive}
              audioLevel={audioLevel}
              frequencyBins={freqBins}
              powerSave={powerSave}
              accentRgb={palette.primaryRgb}
              hue={palette.hue}
            />
          </div>
          <NimmyOrb3D
            ref={companionRef}
            state={orbState}
            powerSave={powerSave}
            motionEnabled={!companionConfig.sleepMode}
            audioLevel={audioLevel}
          />
        </div>

        {/* Center Status Stream Readout below Orb */}
        <div className="mt-1 flex flex-col items-center gap-0.5 text-center font-hud-mono pointer-events-auto">
          <div className="flex items-center gap-2.5 text-[11px] sm:text-xs tracking-[0.2em] uppercase hud-accent-text">
            <span>{orbState.toUpperCase()}</span>
            <span className="text-slate-500">•</span>
            <span className="text-slate-300">
              {telemetry?.llm_provider_mode?.toUpperCase() || "LOCAL"}
            </span>
            <span className="text-slate-500">•</span>
            <span className={backendOnline ? "text-emerald-300" : "text-amber-300"}>
              {backendLabel}
            </span>
          </div>
          <p className="hidden sm:block text-[11px] text-slate-400 tracking-wider">
            {telemetry?.trace_stats
              ? `TRACES: ${telemetry.trace_stats.total_traces} | AVG LATENCY: ${telemetry.trace_stats.avg_latency_ms}MS | TOKENS: ${telemetry.trace_stats.total_tokens}`
              : "START SERVICES/AI-BRAIN FOR LIVE PERSISTENCE"}
          </p>
        </div>
      </div>

      {/* Mobile Right-Side Floating Quick Triggers (top-level z-30 so never blocked by z-20) */}
      {mobileSection === "orb" && (
        <div className="lg:hidden fixed right-3 top-28 flex flex-col gap-2 z-30">
          <button
            type="button"
            onClick={() => setMobileSection("audio")}
            aria-label="Open Audio Spectrum"
            className="p-2.5 rounded-xl hud-panel hud-accent-text cursor-pointer"
          >
            <Activity className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={() => setMobileSection("data")}
            aria-label="Open Data Center"
            className="p-2.5 rounded-xl hud-panel hud-accent-text cursor-pointer"
          >
            <Sliders className="w-4 h-4" />
          </button>
        </div>
      )}

      {/* 4-CORNER HUD GRID (Desktop) / Sectioned Stack (Mobile) */}
      <div className="relative z-20 lg:h-full w-full px-3 pt-2 pb-20 lg:p-4 lg:pb-4 grid grid-cols-1 lg:grid-cols-12 lg:grid-rows-12 gap-3 sm:gap-4 pointer-events-none">
        {/* TOP-LEFT: SYSTEM STATUS */}
        <section
          aria-label="System Status"
          className={`${
            mobileSection === "status" ? "flex" : "hidden lg:flex"
          } lg:col-span-4 xl:col-span-3 lg:row-span-5 hud-panel rounded-xl p-3.5 flex-col justify-between pointer-events-auto`}
        >
          <div className="flex items-center justify-between border-b border-white/10 pb-2">
            <div className="flex items-center gap-2 font-hud-mono text-xs tracking-[0.16em] uppercase text-white">
              <span>SYSTEM STATUS</span>
              <span
                className={`w-2 h-2 rounded-full ${
                  backendOnline ? "bg-emerald-400" : "bg-amber-400"
                }`}
              />
            </div>
            <span className="font-hud-mono text-xs hud-accent-text">{clockText}</span>
          </div>

          <div className="h-14 my-2 rounded-lg bg-[#040812]/90 border border-white/10 px-2 py-1">
            <AudioVisualizerHUD
              mode="waveform"
              active={backendOnline || vizActive}
              audioLevel={backendOnline ? Math.max(0.35, audioLevel) : 0.08}
              frequencyBins={freqBins}
              powerSave={powerSave}
              accentRgb={palette.primaryRgb}
              hue={palette.hue}
            />
          </div>

          <div className="grid grid-cols-2 gap-x-4 gap-y-1.5 font-hud-mono text-[11px]">
            <div className="flex justify-between">
              <span className="text-slate-400">BRAIN:</span>
              <span className={backendOnline ? "text-emerald-300" : "text-amber-300"}>
                {backendLabel}
              </span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-400">MODE:</span>
              <span className="hud-accent-text uppercase">
                {telemetry?.llm_provider_mode || "AUTO"}
              </span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-400">TASKS:</span>
              <span className="text-white">{pendingTasks}</span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-400">MEMORY:</span>
              <span className="text-white">{memories.length}</span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-400">AUTO:</span>
              <span className="text-white">
                {automations.filter((a) => a.status === "active").length}
              </span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-400">LATENCY:</span>
              <span className="text-white">
                {telemetry?.trace_stats ? `${telemetry.trace_stats.avg_latency_ms}ms` : "—"}
              </span>
            </div>
          </div>

          <div className="mt-2 pt-2 border-t border-white/10 flex items-center justify-between font-hud-mono text-[10px] text-slate-400">
            <span className="truncate">
              MODEL:{" "}
              <span className="text-slate-200">
                {telemetry?.ollama_configured
                  ? "OLLAMA LOCAL"
                  : telemetry?.model_in_use || "NOT CONFIRMED"}
              </span>
            </span>
            <button
              type="button"
              onClick={() => loadHudData()}
              className="inline-flex items-center gap-1 hud-accent-text hover:text-white cursor-pointer shrink-0"
            >
              <RefreshCw className="w-3 h-3" />
              SYNC
            </button>
          </div>
        </section>

        {/* CENTER SPACER ON DESKTOP */}
        <div className="hidden lg:block lg:col-span-4 xl:col-span-6 lg:row-span-12 pointer-events-none" />

        {/* TOP-RIGHT: DATA CENTER */}
        <section
          aria-label="Data Center"
          className={`${
            mobileSection === "data" ? "flex" : "hidden lg:flex"
          } lg:col-span-4 xl:col-span-3 lg:row-span-7 hud-panel rounded-xl p-3.5 flex-col pointer-events-auto overflow-hidden`}
        >
          <div className="flex items-center justify-between border-b border-white/10 pb-2 mb-2">
            <span className="font-hud-mono text-xs tracking-[0.16em] uppercase text-white">
              DATA CENTER
            </span>
            <div className="flex items-center gap-2 font-hud-mono text-[10px]">
              <Link href="/chat" className="text-slate-400 hover:text-white">
                CHAT
              </Link>
              <Link href="/library" className="text-slate-400 hover:text-white">
                LIBRARY
              </Link>
              <Link href="/tools" className="text-slate-400 hover:text-white">
                TOOLS
              </Link>
            </div>
          </div>

          {/* Data Center Sub-Tabs */}
          <div
            role="tablist"
            aria-label="Data Center Tabs"
            className="flex flex-wrap gap-1 border-b border-white/10 pb-2 mb-2.5 font-hud-mono text-[10px]"
          >
            {(
              [
                { id: "controls", label: "CONTROLS" },
                { id: "tasks", label: `TASKS(${pendingTasks})` },
                { id: "memory", label: `MEMORY(${memories.length})` },
                { id: "schedule", label: "SCHEDULE" },
                { id: "skills", label: "SKILLS/MCP" },
                { id: "traces", label: "TRACES" },
              ] as Array<{ id: DataCenterTab; label: string }>
            ).map((t) => {
              const active = dataTab === t.id;
              return (
                <button
                  key={t.id}
                  role="tab"
                  aria-selected={active}
                  type="button"
                  onClick={() => setDataTab(t.id)}
                  className={`px-2 py-1 rounded uppercase cursor-pointer transition-colors ${
                    active
                      ? "hud-accent-bg hud-accent-text border hud-accent-border"
                      : "text-slate-400 hover:text-white border border-transparent"
                  }`}
                >
                  {t.label}
                </button>
              );
            })}
          </div>

          {/* Data Center Body */}
          <div className="flex-1 overflow-y-auto pr-1 space-y-3 text-xs">
            {dataTab === "controls" && (
              <div className="space-y-3 font-hud-mono">
                <div className="space-y-2">
                  <div className="text-[11px] text-slate-400">NIMMY VIEW</div>
                  <div className="flex flex-wrap gap-2">
                    <button type="button" onClick={() => companionRef.current?.rotate(-30)} className="min-h-10 rounded border border-white/15 px-2 hover:bg-white/5 cursor-pointer">Turn left</button>
                    <button type="button" onClick={() => companionRef.current?.rotate(30)} className="min-h-10 rounded border border-white/15 px-2 hover:bg-white/5 cursor-pointer">Turn right</button>
                    <button type="button" onClick={() => companionRef.current?.zoom(-0.15)} className="min-h-10 rounded border border-white/15 px-2 hover:bg-white/5 cursor-pointer">Zoom out</button>
                    <button type="button" onClick={() => companionRef.current?.zoom(0.15)} className="min-h-10 rounded border border-white/15 px-2 hover:bg-white/5 cursor-pointer">Zoom in</button>
                    <button type="button" onClick={() => companionRef.current?.resetView()} className="min-h-10 rounded border border-white/15 px-2 hover:bg-white/5 cursor-pointer">Reset view</button>
                  </div>
                  <label className="flex min-h-10 items-center justify-between gap-2 text-slate-300">Companion motion<input type="checkbox" checked={!companionConfig.sleepMode} onChange={(event) => writeHydroStudioConfig({ sleepMode: !event.target.checked })} className="h-4 w-4 accent-violet-400" /></label>
                  <Link href="/studio" className="inline-block py-2 text-violet-300 underline">Open Companion Studio</Link>
                </div>

                <div className="space-y-1">
                  <div className="flex justify-between text-[11px]">
                    <span className="text-slate-400">AUDIO REACTIVITY</span>
                    <span className="hud-accent-text">{sensitivity.toFixed(1)}</span>
                  </div>
                  <input
                    type="range"
                    min="0.4"
                    max="2.5"
                    step="0.1"
                    value={sensitivity}
                    onChange={(e) => setSensitivity(Number(e.target.value))}
                    aria-label="Audio Reactivity"
                    className="w-full accent-current hud-accent-text cursor-pointer"
                  />
                </div>

                <div className="pt-1">
                  <div className="text-[11px] text-slate-400 mb-2">THEME PALETTE</div>
                  <div className="flex items-center gap-2.5">
                    {HUD_THEME_PRESETS.map((preset) => {
                      const active = preset.hue === hudHue;
                      return (
                        <button
                          key={preset.id}
                          type="button"
                          onClick={() => handleSelectHue(preset.hue)}
                          aria-label={`Theme ${preset.label}`}
                          aria-pressed={active}
                          title={preset.label}
                          className={`w-6 h-6 rounded-full cursor-pointer transition-transform ${
                            active ? "scale-115 ring-2 ring-white" : "opacity-80 hover:opacity-100"
                          }`}
                          style={{ backgroundColor: preset.hex }}
                        />
                      );
                    })}
                  </div>
                </div>

                <div className="pt-1 space-y-1.5">
                  <div className="text-[11px] text-slate-400">VOICE &amp; POWER</div>
                  <div className="grid grid-cols-3 gap-1.5 text-[10px]">
                    <button
                      type="button"
                      onClick={() => setTtsEnabled((v) => !v)}
                      className={`py-1.5 px-2 rounded border cursor-pointer flex items-center justify-center gap-1 ${
                        ttsEnabled
                          ? "hud-accent-bg hud-accent-text hud-accent-border"
                          : "border-white/15 text-slate-300"
                      }`}
                    >
                      {ttsEnabled ? <Volume2 className="w-3 h-3" /> : <VolumeX className="w-3 h-3" />}
                      TTS
                    </button>
                    <button
                      type="button"
                      onClick={handleTogglePowerSave}
                      className={`py-1.5 px-2 rounded border cursor-pointer flex items-center justify-center gap-1 ${
                        powerSave
                          ? "bg-emerald-500/20 text-emerald-200 border-emerald-400/40"
                          : "border-white/15 text-slate-300"
                      }`}
                    >
                      {powerSave ? (
                        <BatteryCharging className="w-3 h-3" />
                      ) : (
                        <Zap className="w-3 h-3" />
                      )}
                      {powerSave ? "ECO" : "NORMAL"}
                    </button>
                    <button
                      type="button"
                      onClick={handleResetHud}
                      className="py-1.5 px-2 rounded border border-white/15 text-slate-300 hover:text-white cursor-pointer"
                    >
                      RESET
                    </button>
                  </div>
                </div>

                <div className="pt-1">
                  <div className="text-[11px] text-slate-400 mb-1.5">COMPANION STATE PREVIEW</div>
                  <div className="grid grid-cols-4 gap-1 text-[10px]">
                    {(["idle", "listening", "thinking", "speaking"] as OrbState[]).map((st) => (
                      <button
                        key={st}
                        type="button"
                        onClick={() => setOrbState(st)}
                        className={`py-1 rounded border uppercase cursor-pointer ${
                          orbState === st
                            ? "hud-accent-bg hud-accent-text hud-accent-border"
                            : "border-white/10 text-slate-400 hover:text-white"
                        }`}
                      >
                        {st.slice(0, 5)}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            )}

            {dataTab === "tasks" && (
              <div className="space-y-2.5">
                <form onSubmit={handleAddNewTask} className="flex gap-1.5">
                  <input
                    type="text"
                    value={newTaskTitle}
                    onChange={(e) => setNewTaskTitle(e.target.value)}
                    placeholder="Add task..."
                    className="flex-1 bg-white/[0.04] border border-white/15 rounded-lg px-2.5 py-1.5 text-xs text-white"
                  />
                  <select
                    value={newTaskPriority}
                    onChange={(e) => setNewTaskPriority(e.target.value as TaskItem["priority"])}
                    aria-label="Priority"
                    className="bg-[#081020] border border-white/15 rounded-lg px-2 py-1.5 text-[11px] text-white"
                  >
                    <option value="low">Low</option>
                    <option value="medium">Med</option>
                    <option value="high">High</option>
                    <option value="urgent">Urg</option>
                  </select>
                  <button
                    type="submit"
                    aria-label="Create task"
                    className="px-2.5 py-1.5 rounded-lg hud-accent-bg border hud-accent-border text-white cursor-pointer"
                  >
                    <Plus className="w-3.5 h-3.5" />
                  </button>
                </form>
                {tasks.length === 0 ? (
                  <p className="text-slate-400 text-[11px]">No tasks stored.</p>
                ) : (
                  tasks.map((t) => (
                    <div
                      key={t.id}
                      className="p-2.5 rounded-lg bg-white/[0.03] border border-white/10 flex items-center justify-between gap-2"
                    >
                      <button
                        type="button"
                        onClick={() => handleToggleTask(t)}
                        className="flex items-center gap-2 text-left flex-1 min-w-0 cursor-pointer"
                      >
                        {t.status === "done" ? (
                          <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
                        ) : (
                          <Circle className="w-3.5 h-3.5 text-slate-400 shrink-0" />
                        )}
                        <span
                          className={`truncate ${
                            t.status === "done" ? "line-through text-slate-500" : "text-slate-100"
                          }`}
                        >
                          {t.title}
                        </span>
                      </button>
                      <button
                        type="button"
                        onClick={() => handleDeleteTask(t.id)}
                        aria-label="Delete task"
                        className="text-slate-400 hover:text-rose-400 cursor-pointer"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  ))
                )}
              </div>
            )}

            {dataTab === "memory" && (
              <div className="space-y-2.5">
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    loadHudData(memoryQuery, traceQuery);
                  }}
                  className="flex gap-1.5"
                >
                  <div className="relative flex-1">
                    <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-2" />
                    <input
                      type="text"
                      value={memoryQuery}
                      onChange={(e) => setMemoryQuery(e.target.value)}
                      placeholder="FTS5 + RRF memory search..."
                      className="w-full bg-white/[0.04] border border-white/15 rounded-lg pl-8 pr-2 py-1.5 text-xs text-white"
                    />
                  </div>
                  <button
                    type="submit"
                    className="px-2.5 py-1.5 rounded-lg hud-accent-bg border hud-accent-border text-white text-[11px] cursor-pointer"
                  >
                    Find
                  </button>
                </form>

                <form onSubmit={handleAddMemory} className="flex gap-1.5">
                  <select
                    value={newMemoryCategory}
                    onChange={(e) => setNewMemoryCategory(e.target.value)}
                    aria-label="Memory category"
                    className="bg-[#081020] border border-white/15 rounded-lg px-2 py-1.5 text-[11px] text-white"
                  >
                    <option value="preference">Pref</option>
                    <option value="goal">Goal</option>
                    <option value="project">Proj</option>
                    <option value="knowledge">Know</option>
                  </select>
                  <input
                    type="text"
                    value={newMemoryText}
                    onChange={(e) => setNewMemoryText(e.target.value)}
                    placeholder="Save explicit memory..."
                    className="flex-1 bg-white/[0.04] border border-white/15 rounded-lg px-2.5 py-1.5 text-xs text-white"
                  />
                  <button
                    type="submit"
                    className="px-2.5 py-1.5 rounded-lg hud-accent-bg border hud-accent-border text-white cursor-pointer"
                  >
                    <Plus className="w-3.5 h-3.5" />
                  </button>
                </form>

                {memories.length === 0 ? (
                  <p className="text-slate-400 text-[11px]">No matching memories.</p>
                ) : (
                  memories.map((m) => (
                    <div
                      key={m.id}
                      className="p-2.5 rounded-lg bg-white/[0.03] border border-white/10 space-y-1"
                    >
                      <div className="flex justify-between font-hud-mono text-[10px] hud-accent-text">
                        <span>{m.category.toUpperCase()}</span>
                        <button
                          type="button"
                          onClick={() => handleDeleteMemory(m.id)}
                          aria-label="Delete memory"
                          className="text-slate-400 hover:text-rose-400 cursor-pointer"
                        >
                          <Trash2 className="w-3 h-3" />
                        </button>
                      </div>
                      <p className="text-slate-200">{m.content}</p>
                    </div>
                  ))
                )}
              </div>
            )}

            {dataTab === "schedule" && (
              <div className="space-y-3">
                <div className="p-2.5 rounded-lg bg-white/[0.03] border border-white/10 space-y-1">
                  <div className="font-hud-mono text-[10px] hud-accent-text uppercase">
                    WHAT HAPPENED TODAY
                  </div>
                  <p className="text-[11px] text-slate-300">
                    {timeline?.summary || "No activity recorded yet."}
                  </p>
                </div>
                <div className="space-y-1.5">
                  <div className="font-hud-mono text-[10px] text-amber-300 uppercase flex items-center gap-1">
                    <Clock className="w-3 h-3" />
                    REMINDERS ({reminders.length}) &amp; EVENTS ({events.length})
                  </div>
                  {reminders.map((r) => (
                    <div
                      key={r.id}
                      className="p-2 rounded-lg bg-white/[0.03] border border-white/10 text-[11px]"
                    >
                      <div className="font-semibold text-white">{r.title}</div>
                      <div className="font-hud-mono text-amber-300 text-[10px]">
                        {new Date(r.scheduled_at).toLocaleString()}
                      </div>
                    </div>
                  ))}
                  {events.map((ev) => (
                    <div
                      key={ev.id}
                      className="p-2 rounded-lg bg-white/[0.03] border border-white/10 text-[11px]"
                    >
                      <div className="font-semibold text-white">{ev.title}</div>
                      <div className="font-hud-mono hud-accent-text text-[10px]">
                        {new Date(ev.start_time).toLocaleString()}
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            )}

            {dataTab === "skills" && (
              <AutomationsHudPanel
                automations={automations}
                proposalStates={proposalStates}
                onConfirmProposal={handleConfirmProposal}
                onCancelProposal={handleCancelProposal}
                onCheckProposal={handleCheckProposal}
                onRefresh={() => loadHudData()}
              />
            )}

            {dataTab === "traces" && (
              <div className="space-y-2.5">
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    loadHudData(memoryQuery, traceQuery);
                  }}
                  className="flex gap-1.5"
                >
                  <input
                    type="text"
                    value={traceQuery}
                    onChange={(e) => setTraceQuery(e.target.value)}
                    placeholder="FTS5 trace search..."
                    className="flex-1 bg-white/[0.04] border border-white/15 rounded-lg px-2.5 py-1.5 text-xs text-white"
                  />
                  <button
                    type="submit"
                    className="px-2.5 py-1.5 rounded-lg hud-accent-bg border hud-accent-border text-white text-[11px] cursor-pointer"
                  >
                    Filter
                  </button>
                </form>

                {traces.map((tr) => (
                  <div
                    key={tr.id}
                    className="p-2 rounded-lg bg-white/[0.03] border border-white/10 font-hud-mono text-[10px] space-y-0.5"
                  >
                    <div className="flex justify-between hud-accent-text">
                      <span>
                        {tr.provider} • {tr.complexity_tier}
                      </span>
                      <span>{tr.latency_ms}ms</span>
                    </div>
                    <div className="text-slate-200 truncate">{tr.query}</div>
                  </div>
                ))}

                <div className="font-hud-mono text-[10px] text-slate-400 pt-1">
                  AUDIT TRAIL ({audits.length})
                </div>
                {audits.slice(0, 8).map((a) => (
                  <div
                    key={a.id}
                    className="p-2 rounded-lg bg-white/[0.03] border border-white/10 font-hud-mono text-[10px] flex justify-between"
                  >
                    <span className="text-slate-200">{a.tool_name}</span>
                    <span className="hud-accent-text uppercase">{a.status}</span>
                  </div>
                ))}
              </div>
            )}
          </div>
        </section>

        {/* BOTTOM-LEFT: NIMMY CHAT (visible on mobile Orb view too, like openclaw-jarvis-ui) */}
        <section
          aria-label="Nimmy Chat"
          className={`${
            mobileSection === "chat" || mobileSection === "orb" ? "flex" : "hidden lg:flex"
          } ${
            mobileSection === "orb" ? "h-[38vh] min-h-[240px]" : "h-[70vh]"
          } lg:h-auto lg:col-span-4 xl:col-span-3 lg:row-span-7 lg:row-start-6 hud-panel rounded-xl p-3.5 flex-col pointer-events-auto overflow-hidden`}
        >
          <div className="flex items-center justify-between border-b border-white/10 pb-2 mb-2">
            <div className="flex items-center gap-2 font-hud-mono text-xs tracking-[0.16em] uppercase text-white">
              <Terminal className="w-3.5 h-3.5 hud-accent-text" />
              <span>NIMMY CHAT</span>
            </div>
            <span
              className={`font-hud-mono text-[10px] ${
                backendOnline ? "text-emerald-300" : "text-amber-300"
              }`}
            >
              {backendLabel}
            </span>
          </div>

          {!backendOnline && (
            <div className="mb-2 px-2.5 py-1.5 rounded-lg bg-amber-500/15 border border-amber-400/30 text-[10px] text-amber-200 flex items-center gap-1.5">
              <AlertCircle className="w-3.5 h-3.5 shrink-0" />
              <span>{telemetry?.error_message || "A configured backend and authorized owner session are required for live AI and saved data."}</span>
            </div>
          )}

          <div className="flex-1 overflow-y-auto space-y-2.5 pr-1">
            {messages.map((m) => (
              <div
                key={m.id}
                className={`flex flex-col ${m.sender === "user" ? "items-end" : "items-start"}`}
              >
                <div
                  className={`max-w-[90%] rounded-xl p-2.5 text-xs leading-relaxed space-y-2 ${
                    m.sender === "user"
                      ? "hud-accent-bg border hud-accent-border text-white"
                      : "bg-white/[0.04] border border-white/10 text-slate-200"
                  }`}
                >
                  <p className="whitespace-pre-wrap">{m.text}</p>
                  {m.proposals?.map((prop) => {
                    const st = proposalStates[prop.request_id] || { state: "pending" };
                    return (
                      <div
                        key={prop.request_id}
                        className="p-2 rounded-lg bg-black/50 border hud-accent-border space-y-1.5"
                      >
                        <div className="flex items-center justify-between font-hud-mono text-[10px] hud-accent-text">
                          <span className="flex items-center gap-1">
                            <ShieldCheck className="w-3 h-3" />
                            {prop.tool_name}
                          </span>
                          <span>{prop.risk_level}</span>
                        </div>
                        <p className="text-[11px] text-slate-300">{prop.summary}</p>
                        {st.state === "pending" ? (
                          <div className="flex gap-1.5">
                            <button
                              type="button"
                              onClick={() => handleConfirmProposal(prop)}
                              className="px-2 py-1 rounded bg-emerald-600 hover:bg-emerald-500 text-white text-[10px] font-semibold cursor-pointer flex items-center gap-1"
                            >
                              <CheckCircle2 className="w-3 h-3" />
                              Confirm
                            </button>
                            <button
                              type="button"
                              onClick={() => handleCancelProposal(prop)}
                              className="px-2 py-1 rounded bg-white/10 hover:bg-white/20 text-slate-200 text-[10px] cursor-pointer flex items-center gap-1"
                            >
                              <XCircle className="w-3 h-3" />
                              Cancel
                            </button>
                          </div>
                        ) : (
                          <div className={`text-[10px] font-hud-mono ${st.state === "executed" ? "text-emerald-300" : "text-amber-200"}`}>{st.note}</div>
                        )}
                        {st.state === "cancel_unconfirmed" && (
                          <div className="flex flex-wrap gap-2">
                            <button type="button" onClick={() => handleCancelProposal(prop)} className="min-h-11 px-3 rounded border border-white/30 text-xs text-amber-100">Retry cancellation</button>
                            <button type="button" onClick={() => handleCheckProposal(prop)} className="min-h-11 px-3 rounded border border-white/30 text-xs text-amber-100">Check saved status</button>
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
                <div className="flex items-center gap-2 mt-0.5 px-1 text-[9px] font-hud-mono text-slate-500">
                  <span>{m.timestamp}</span>
                  {m.sender === "nimmy" && (
                    <>
                      <button
                        type="button"
                        onClick={async () => {
                          setLikedMessages((prev) => ({ ...prev, [m.id]: true }));
                          await submitFeedback({
                            session_id: "web-hud",
                            message_id: m.id,
                            is_positive: true,
                            feedback_text: m.text,
                          });
                        }}
                        aria-label="Thumbs up"
                        className={`cursor-pointer ${
                          likedMessages[m.id] ? "text-emerald-400" : "hover:text-emerald-300"
                        }`}
                      >
                        <ThumbsUp className="w-2.5 h-2.5" />
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setTargetMessage({ id: m.id, text: m.text });
                          setFeedbackModalOpen(true);
                        }}
                        aria-label="Correct Nimmy"
                        className="hover:text-rose-300 cursor-pointer"
                      >
                        <ThumbsDown className="w-2.5 h-2.5" />
                      </button>
                    </>
                  )}
                </div>
              </div>
            ))}
            <div ref={messagesEndRef} />
          </div>

          <form
            onSubmit={handleSendMessage}
            className="mt-2 pt-2 border-t border-white/10 flex items-center gap-1.5"
          >
            <button
              type="button"
              onClick={handleToggleMic}
              aria-pressed={micActive}
              aria-label="Toggle microphone"
              className={`p-2 rounded-lg border cursor-pointer ${
                micActive
                  ? "bg-rose-500/20 border-rose-400/50 text-rose-200"
                  : "bg-white/[0.04] border-white/15 text-slate-300 hover:text-white"
              }`}
            >
              {micActive ? <Mic className="w-3.5 h-3.5" /> : <MicOff className="w-3.5 h-3.5" />}
            </button>
            <input
              type="text"
              value={inputPrompt}
              onChange={(e) => setInputPrompt(e.target.value)}
              placeholder="TYPE A MESSAGE..."
              disabled={isProcessing}
              className="flex-1 min-w-0 bg-white/[0.04] border border-white/15 rounded-lg px-3 py-2 text-xs text-white placeholder-slate-500"
            />
            <button
              type="submit"
              disabled={!inputPrompt.trim() || isProcessing}
              className="px-3 py-2 rounded-lg hud-accent-bg border hud-accent-border disabled:opacity-50 text-white text-xs font-hud-mono cursor-pointer flex items-center gap-1"
            >
              <Send className="w-3 h-3" />
              SEND
            </button>
          </form>
        </section>

        {/* BOTTOM-RIGHT: AUDIO SPECTRUM ANALYZER */}
        <section
          aria-label="Audio Spectrum"
          className={`${
            mobileSection === "audio" ? "flex" : "hidden lg:flex"
          } lg:col-span-4 xl:col-span-3 lg:row-span-5 lg:col-start-9 xl:col-start-10 lg:row-start-8 hud-panel rounded-xl p-3.5 flex-col justify-between pointer-events-auto`}
        >
          <div className="flex items-center justify-between border-b border-white/10 pb-2">
            <span className="font-hud-mono text-xs tracking-[0.16em] uppercase text-white flex items-center gap-1.5">
              <Activity className="w-3.5 h-3.5 hud-accent-text" />
              AUDIO // {visualizerMode.toUpperCase()}
            </span>
            <div className="flex items-center gap-1 font-hud-mono text-[10px]">
              {(["spectrum", "waveform", "ring"] as VisualizerMode[]).map((m) => (
                <button
                  key={m}
                  type="button"
                  onClick={() => handleSelectVisualizer(m)}
                  className={`px-1.5 py-0.5 rounded uppercase cursor-pointer ${
                    visualizerMode === m
                      ? "hud-accent-bg hud-accent-text border hud-accent-border"
                      : "text-slate-400 hover:text-white"
                  }`}
                >
                  {m.slice(0, 4)}
                </button>
              ))}
            </div>
          </div>

          <div className="flex-1 my-2 min-h-[110px] rounded-lg bg-[#040812]/90 border border-white/10 p-2">
            <AudioVisualizerHUD
              mode={visualizerMode === "off" ? "spectrum" : visualizerMode}
              active={vizActive}
              audioLevel={audioLevel}
              frequencyBins={freqBins}
              powerSave={powerSave}
              accentRgb={palette.primaryRgb}
              hue={palette.hue}
            />
          </div>

          {voiceError && <p className="text-[10px] text-rose-300 mb-1">{voiceError}</p>}

          <div className="flex items-center justify-between font-hud-mono text-[10px] text-slate-400 pt-1 border-t border-white/10">
            <span className="truncate">
              LIVEKIT:{" "}
              <span className={voiceStatus?.configured ? "text-emerald-300" : "text-slate-400"}>
                {voiceStatus?.configured
                  ? `${voiceStatus.agent_name} (${
                      voiceStatus.local_identity_allowed ? "LOCAL OK" : "AUTH REQ"
                    })`
                  : "UNCONFIGURED"}
              </span>
            </span>
            <button
              type="button"
              onClick={handleToggleMic}
              className={`px-2.5 py-1 rounded border cursor-pointer shrink-0 ${
                micActive
                  ? "bg-rose-500/20 border-rose-400/50 text-rose-200"
                  : "hud-accent-bg hud-accent-border hud-accent-text"
              }`}
            >
              {micActive ? "STOP MIC" : "LIVE MIC"}
            </button>
          </div>
        </section>
      </div>

      {/* Mobile Floating HUD Toolbar */}
      <nav
        aria-label="Mobile HUD Quick Bar"
        className="lg:hidden fixed bottom-3 inset-x-3 z-40 hud-panel rounded-2xl px-2 py-1.5 flex items-center justify-around gap-1"
      >
        {(
          [
            { id: "orb", label: "ORB", icon: Brain },
            { id: "chat", label: "CHAT", icon: Terminal },
            { id: "data", label: "DATA", icon: Workflow },
            { id: "status", label: "STATUS", icon: Activity },
            { id: "audio", label: "AUDIO", icon: Sliders },
          ] as Array<{
            id: MobileSection;
            label: string;
            icon: React.ComponentType<{ className?: string }>;
          }>
        ).map((item) => {
          const Icon = item.icon;
          const active = mobileSection === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => setMobileSection(item.id)}
              className={`flex flex-col items-center gap-0.5 px-2.5 py-1 rounded-xl text-[10px] font-hud-mono cursor-pointer ${
                active ? "hud-accent-bg hud-accent-text" : "text-slate-400"
              }`}
            >
              <Icon className="w-4 h-4" />
              <span>{item.label}</span>
            </button>
          );
        })}
      </nav>

      <NimmyFeedbackModal
        isOpen={feedbackModalOpen}
        onClose={() => setFeedbackModalOpen(false)}
        messageText={targetMessage.text}
        messageId={targetMessage.id}
        onCorrectionApplied={(ack) => {
          setMessages((prev) => [
            ...prev,
            {
              id: `nimmy-corr-${Date.now()}`,
              sender: "nimmy",
              text: ack,
              timestamp: new Date().toLocaleTimeString([], {
                hour: "2-digit",
                minute: "2-digit",
              }),
            },
          ]);
        }}
      />
    </div>
  );
}
