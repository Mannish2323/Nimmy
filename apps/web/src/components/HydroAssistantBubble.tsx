"use client";

import React, {
  useCallback,
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import {
  BrainCircuit,
  Check,
  CheckCircle2,
  Copy,
  Droplets,
  Eraser,
  ExternalLink,
  Loader2,
  Mic,
  MicOff,
  RefreshCw,
  RotateCcw,
  Send,
  ShieldAlert,
  Sparkles,
  Trash2,
  Volume2,
  VolumeX,
  X,
} from "lucide-react";
import {
  brainStatusLabel,
  cancelToolProposal,
  checkToolProposalOutcome,
  executeToolProposal,
  fetchBrainTelemetry,
  sendChatMessage,
  type BrainTelemetry,
  type ChatMessage,
  type ToolProposal,
} from "@/lib/api";
import {
  clampBubblePosition,
  computeBinCenter,
  computeBinProximity,
  createShatterParticles,
  snapBubbleToHorizontalEdge,
  stepShatterParticles,
  type BubblePosition,
  type ShatterParticle,
  type ViewportBounds,
} from "@/lib/hydroBubblePhysics";
import { ORB_STATE_CONFIG, type OrbState } from "@/components/NimmyOrb3D";
import HydroSlimeMascot from "@/components/HydroSlimeMascot";
import {
  DEFAULT_HYDRO_STUDIO_CONFIG,
  readHydroStudioConfig,
  subscribeHydroStudioConfig,
} from "@/lib/hydroStudioConfig";

const getStudioServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

interface BubbleFeedMessage {
  id: string;
  role: "user" | "assistant";
  content: string;
  timestamp: string;
  offline?: boolean;
  proposals?: ToolProposal[];
  proposalStates?: Record<string, "pending" | "working" | "executed" | "cancelled" | "failed" | "cancel_unconfirmed">;
  proposalFeedback?: Record<string, string>;
  error?: boolean;
}

interface SpeechRecognitionAlternativeLike {
  transcript: string;
}

interface SpeechRecognitionResultLike {
  isFinal: boolean;
  0: SpeechRecognitionAlternativeLike;
}

interface SpeechRecognitionEventLike {
  results: ArrayLike<SpeechRecognitionResultLike>;
}

interface SpeechRecognitionErrorEventLike {
  error: string;
}

interface BrowserSpeechRecognition {
  lang: string;
  interimResults: boolean;
  continuous: boolean;
  onresult: ((ev: SpeechRecognitionEventLike) => void) | null;
  onerror: ((ev: SpeechRecognitionErrorEventLike) => void) | null;
  onend: (() => void) | null;
  start: () => void;
  stop: () => void;
}

type SpeechRecognitionCtor = new () => BrowserSpeechRecognition;

const BUBBLE_SIZE = 74;
const BIN_SIZE = 70;
const BIN_BOTTOM_OFFSET = 28;
const BIN_CAPTURE_RADIUS = 82;
const STORAGE_HISTORY_KEY = "nimmy_hydro_bubble_history_v1";

const DEFAULT_WELCOME_MESSAGE: BubbleFeedMessage = {
  id: "hydro-welcome",
  role: "assistant",
  content:
    "Hi! I’m Nimmy’s Hydro Ball Assistant. Tap a command, speak, or drag me to the bottom bin anytime.",
  timestamp: "Ready",
};

function loadInitialMessages(): BubbleFeedMessage[] {
  if (typeof window === "undefined") return [DEFAULT_WELCOME_MESSAGE];
  try {
    const raw = window.localStorage.getItem(STORAGE_HISTORY_KEY);
    if (!raw) return [DEFAULT_WELCOME_MESSAGE];
    const parsed = JSON.parse(raw) as BubbleFeedMessage[];
    if (Array.isArray(parsed) && parsed.length > 0) {
      return parsed.slice(-30);
    }
  } catch {
    // Ignore corrupted storage
  }
  return [DEFAULT_WELCOME_MESSAGE];
}

const QUICK_COMMANDS: Array<{ label: string; command: string }> = [
  { label: "Set Reminder", command: "Remind me at 6 PM to hydrate" },
  { label: "Save Memory", command: "Remember I prefer hydro glass UI" },
  { label: "Plan My Day", command: "Plan my day" },
  { label: "What Happened?", command: "What happened today?" },
];

const subscribeNoop = () => () => {};
const getClientSnapshot = () => true;
const getServerSnapshot = () => false;

function getSpeechRecognitionCtor(): SpeechRecognitionCtor | null {
  if (typeof window === "undefined") return null;
  const win = window as unknown as {
    SpeechRecognition?: SpeechRecognitionCtor;
    webkitSpeechRecognition?: SpeechRecognitionCtor;
  };
  return win.SpeechRecognition ?? win.webkitSpeechRecognition ?? null;
}

export default function HydroAssistantBubble() {
  const router = useRouter();
  const pathname = usePathname();
  const isClient = useSyncExternalStore(
    subscribeNoop,
    getClientSnapshot,
    getServerSnapshot
  );

  const [orbState, setOrbState] = useState<OrbState>("idle");
  const [isOpen, setIsOpen] = useState(false);
  const [isDismissed, setIsDismissed] = useState(false);
  const [isDragging, setIsDragging] = useState(false);
  const [isHovering, setIsHovering] = useState(false);
  const [inBinZone, setInBinZone] = useState(false);
  const [binScale, setBinScale] = useState(1);

  const [viewport, setViewport] = useState<ViewportBounds>({
    width: 1200,
    height: 800,
    margin: 18,
    bottomSafeInset: 24,
  });
  const [position, setPosition] = useState<BubblePosition>({ x: 1080, y: 690 });

  const [telemetry, setTelemetry] = useState<BrainTelemetry>({
    service: "nimmy-ai-brain",
    status: "offline",
  });
  const [input, setInput] = useState("");
  const [isSending, setIsSending] = useState(false);
  const [isListeningVoice, setIsListeningVoice] = useState(false);
  const [ttsEnabled, setTtsEnabled] = useState(true);
  const [voiceNotice, setVoiceNotice] = useState<string | null>(null);
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const [hatOverride, setHatOverride] = useState<boolean | null>(null);
  const [messages, setMessages] = useState<BubbleFeedMessage[]>(loadInitialMessages);
  const studioCfg = useSyncExternalStore(
    subscribeHydroStudioConfig,
    readHydroStudioConfig,
    getStudioServerSnapshot
  );
  const bubbleDiameter = studioCfg.bubbleSize;

  const shatterCanvasRef = useRef<HTMLCanvasElement>(null);
  const shatterParticlesRef = useRef<ShatterParticle[]>([]);
  const shatterRafRef = useRef<number | null>(null);
  const dragMetaRef = useRef<{
    pointerId: number | null;
    startClientX: number;
    startClientY: number;
    startBubbleX: number;
    startBubbleY: number;
    moved: boolean;
  }>({
    pointerId: null,
    startClientX: 0,
    startClientY: 0,
    startBubbleX: 0,
    startBubbleY: 0,
    moved: false,
  });
  const speechRecRef = useRef<BrowserSpeechRecognition | null>(null);
  const feedEndRef = useRef<HTMLDivElement>(null);
  const proposalRequestsRef = useRef(new Set<string>());

  const refreshHealth = useCallback(async () => {
    const status = await fetchBrainTelemetry();
    setTelemetry(status);
  }, []);

  useEffect(() => {
    if (!isClient) return;

    const updateBounds = () => {
      const bounds: ViewportBounds = {
        width: window.innerWidth,
        height: window.innerHeight,
        margin: 18,
        bottomSafeInset: 22,
      };
      setViewport(bounds);
      setPosition((prev) =>
        prev.x === 1080 && prev.y === 690
          ? clampBubblePosition(
              {
                x: bounds.width - BUBBLE_SIZE - 20,
                y: bounds.height - BUBBLE_SIZE - 26,
              },
              BUBBLE_SIZE,
              bounds
            )
          : clampBubblePosition(prev, BUBBLE_SIZE, bounds)
      );
    };

    const rafInit = requestAnimationFrame(() => {
      updateBounds();
      void refreshHealth();
    });
    window.addEventListener("resize", updateBounds);

    return () => {
      cancelAnimationFrame(rafInit);
      window.removeEventListener("resize", updateBounds);
      if (shatterRafRef.current !== null) {
        cancelAnimationFrame(shatterRafRef.current);
      }
      speechRecRef.current?.stop();
    };
  }, [isClient, refreshHealth]);

  useEffect(() => {
    feedEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isOpen]);

  useEffect(() => {
    if (!isClient) return;
    try {
      window.localStorage.setItem(
        STORAGE_HISTORY_KEY,
        JSON.stringify(messages.slice(-30))
      );
    } catch {
      // Ignore quota errors
    }
  }, [isClient, messages]);

  useEffect(() => {
    if (!isClient) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.altKey && e.key.toLowerCase() === "n") {
        e.preventDefault();
        if (isDismissed) {
          setIsDismissed(false);
          setIsOpen(true);
        } else {
          setIsOpen((prev) => !prev);
        }
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [isClient, isDismissed]);

  const launchShatterBurst = useCallback(
    (originX: number, originY: number, currentOrbState: OrbState) => {
      const canvas = shatterCanvasRef.current;
      if (!canvas) return;
      const ctx = canvas.getContext("2d");
      if (!ctx) return;

      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = window.innerWidth * dpr;
      canvas.height = window.innerHeight * dpr;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

      const cfg = ORB_STATE_CONFIG[currentOrbState];
      shatterParticlesRef.current = createShatterParticles(
        originX,
        originY,
        cfg.primaryColor,
        cfg.accentColor,
        46
      );

      let lastTime = performance.now();
      const tick = (now: number) => {
        const dt = (now - lastTime) / 1000;
        lastTime = now;

        ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
        shatterParticlesRef.current = stepShatterParticles(
          shatterParticlesRef.current,
          dt
        );

        for (const p of shatterParticlesRef.current) {
          ctx.save();
          ctx.globalAlpha = Math.max(0, Math.min(1, p.alpha));
          ctx.fillStyle = p.color;
          if (p.kind === "beam") {
            ctx.strokeStyle = p.color;
            ctx.lineWidth = p.radius * 0.75;
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.moveTo(p.x, p.y);
            ctx.lineTo(p.x - p.vx * 0.035, p.y - p.vy * 0.035);
            ctx.stroke();
          } else {
            ctx.beginPath();
            ctx.arc(p.x, p.y, p.radius, 0, Math.PI * 2);
            ctx.fill();
          }
          ctx.restore();
        }

        if (shatterParticlesRef.current.length > 0) {
          shatterRafRef.current = requestAnimationFrame(tick);
        } else {
          ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
          shatterRafRef.current = null;
        }
      };

      if (shatterRafRef.current !== null) {
        cancelAnimationFrame(shatterRafRef.current);
      }
      shatterRafRef.current = requestAnimationFrame(tick);
    },
    []
  );

  const dismissToBin = useCallback(
    (dropX: number, dropY: number) => {
      launchShatterBurst(dropX, dropY, orbState);
      setIsOpen(false);
      setIsDragging(false);
      setInBinZone(false);
      setBinScale(1);
      setIsDismissed(true);
    },
    [launchShatterBurst, orbState]
  );

  const restoreBubble = () => {
    setPosition(
      clampBubblePosition(
        {
          x: viewport.width - BUBBLE_SIZE - 20,
          y: viewport.height - BUBBLE_SIZE - 26,
        },
        BUBBLE_SIZE,
        viewport
      )
    );
    setIsDismissed(false);
    setOrbState("idle");
  };

  const speakReply = useCallback(
    (text: string) => {
      if (!ttsEnabled || typeof window === "undefined") return;
      if (!("speechSynthesis" in window)) return;
      try {
        window.speechSynthesis.cancel();
        const utterance = new SpeechSynthesisUtterance(text);
        utterance.rate = 1.02;
        utterance.onend = () => {
          setOrbState((cur) => (cur === "speaking" ? "idle" : cur));
        };
        window.speechSynthesis.speak(utterance);
      } catch {
        // Ignore TTS platform errors
      }
    },
    [ttsEnabled]
  );

  const handleSubmitText = useCallback(
    async (rawText: string) => {
      const trimmed = rawText.trim();
      if (!trimmed || isSending) return;

      const userMsg: BubbleFeedMessage = {
        id: `u-${Date.now()}`,
        role: "user",
        content: trimmed,
        timestamp: new Date().toLocaleTimeString([], {
          hour: "2-digit",
          minute: "2-digit",
        }),
      };

      const historyPayload: ChatMessage[] = messages
        .filter((m) => m.id !== "hydro-welcome")
        .map((m) => ({ role: m.role, content: m.content }))
        .concat({ role: "user", content: trimmed });

      setMessages((prev) => [...prev, userMsg]);
      setInput("");
      setVoiceNotice(null);
      setIsSending(true);
      setOrbState("thinking");

      try {
        const res = await sendChatMessage(historyPayload, "web-hydro-bubble");
        const isOffline = Boolean(res.offline);
        setTelemetry((prev) => ({
          ...prev,
          status: res.error?.code ?? (isOffline ? "offline" : "operational"),
          error_message: res.error ? res.reply : undefined,
        }));

        const initialStates: Record<string, "pending"> = {};
        for (const p of res.tool_proposals ?? []) {
          initialStates[p.request_id] = "pending";
        }

        const assistantMsg: BubbleFeedMessage = {
          id: `a-${Date.now()}`,
          role: "assistant",
          content: res.reply,
          timestamp: new Date().toLocaleTimeString([], {
            hour: "2-digit",
            minute: "2-digit",
          }),
          offline: isOffline,
          error: Boolean(res.error),
          proposals: res.tool_proposals,
          proposalStates: initialStates,
          proposalFeedback: {},
        };

        setMessages((prev) => [...prev, assistantMsg]);
        setOrbState("speaking");
        speakReply(res.reply);
        setTimeout(() => {
          setOrbState((cur) => (cur === "speaking" ? "idle" : cur));
        }, 3200);
      } catch {
        setMessages((prev) => [
          ...prev,
          {
            id: `err-${Date.now()}`,
            role: "assistant",
            content:
              "Could not reach Nimmy AI Brain right now. Check your connection and retry.",
            timestamp: "Error",
            error: true,
          },
        ]);
        setOrbState("idle");
      } finally {
        setIsSending(false);
      }
    },
    [isSending, messages, speakReply]
  );

  const handleConfirmProposal = async (
    messageId: string,
    proposal: ToolProposal
  ) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setMessages((prev) => prev.map((m): BubbleFeedMessage => m.id !== messageId ? m : {
      ...m,
      proposalStates: { ...m.proposalStates, [proposal.request_id]: "working" },
      proposalFeedback: { ...m.proposalFeedback, [proposal.request_id]: "Submitting the reviewed action…" },
    }));
    setOrbState("thinking");
    let success = false;
    let feedbackMsg = "";
    try {
      const result = await executeToolProposal({
        request_id: proposal.request_id,
        tool_name: proposal.tool_name,
        arguments: proposal.arguments,
        arguments_hash: proposal.arguments_hash,
        confirmed: true,
        source: "web",
      });
      success = result.success;
      feedbackMsg = result.message;
    } catch (err) {
      success = false;
      feedbackMsg =
        err instanceof Error
          ? err.message
          : "Execution failed because AI Brain is unreachable.";
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }

    setMessages((prev) =>
      prev.map((m) => {
        if (m.id !== messageId) return m;
        return {
          ...m,
          proposalStates: {
            ...(m.proposalStates ?? {}),
            [proposal.request_id]: success ? "executed" : "failed",
          },
          proposalFeedback: {
            ...(m.proposalFeedback ?? {}),
            [proposal.request_id]: feedbackMsg,
          },
        };
      })
    );

    setOrbState(success ? "speaking" : "idle");
    if (success) {
      speakReply(feedbackMsg);
      setTimeout(() => setOrbState("idle"), 2600);
    }
  };

  const handleCancelProposal = async (
    messageId: string,
    proposal: ToolProposal
  ) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setMessages((prev) => prev.map((m): BubbleFeedMessage => m.id !== messageId ? m : {
      ...m,
      proposalStates: { ...m.proposalStates, [proposal.request_id]: "working" },
      proposalFeedback: { ...m.proposalFeedback, [proposal.request_id]: "Waiting for cancellation confirmation…" },
    }));
    try {
      const result = await cancelToolProposal({
        request_id: proposal.request_id,
        tool_name: proposal.tool_name,
        reason: "user_cancelled",
      });
      setMessages((prev) => prev.map((m): BubbleFeedMessage => m.id !== messageId ? m : {
        ...m,
        proposalStates: { ...m.proposalStates, [proposal.request_id]: result.synced ? "cancelled" : "cancel_unconfirmed" },
        proposalFeedback: { ...m.proposalFeedback, [proposal.request_id]: result.message },
      }));
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }
  };

  const handleCheckProposal = async (messageId: string, proposal: ToolProposal) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setMessages((prev) => prev.map((m): BubbleFeedMessage => m.id !== messageId ? m : {
      ...m,
      proposalStates: { ...m.proposalStates, [proposal.request_id]: "working" },
      proposalFeedback: { ...m.proposalFeedback, [proposal.request_id]: "Checking this review's saved status…" },
    }));
    try {
      const outcome = await checkToolProposalOutcome(proposal);
      setMessages((prev) => prev.map((m): BubbleFeedMessage => m.id !== messageId ? m : {
        ...m,
        proposalStates: {
          ...m.proposalStates,
          [proposal.request_id]: outcome.state === "executed" || outcome.state === "cancelled" || outcome.state === "failed" ? outcome.state : "cancel_unconfirmed",
        },
        proposalFeedback: { ...m.proposalFeedback, [proposal.request_id]: outcome.message },
      }));
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }
  };

  const toggleVoiceCapture = () => {
    if (isListeningVoice) {
      speechRecRef.current?.stop();
      setIsListeningVoice(false);
      setOrbState("idle");
      return;
    }

    const Ctor = getSpeechRecognitionCtor();
    if (!Ctor) {
      setVoiceNotice(
        "Voice speech recognition is unavailable in this browser. Type your command below instead."
      );
      return;
    }

    try {
      const recognition = new Ctor();
      recognition.lang = "en-IN";
      recognition.interimResults = true;
      recognition.continuous = false;

      let latestTranscript = "";
      recognition.onresult = (ev) => {
        let combined = "";
        for (let i = 0; i < ev.results.length; i++) {
          combined += ev.results[i][0]?.transcript ?? "";
        }
        latestTranscript = combined.trim();
        setInput(latestTranscript);
        const last = ev.results[ev.results.length - 1];
        if (last?.isFinal && latestTranscript) {
          setIsListeningVoice(false);
          void handleSubmitText(latestTranscript);
        }
      };

      recognition.onerror = (ev) => {
        setIsListeningVoice(false);
        setOrbState("idle");
        setVoiceNotice(
          ev.error === "not-allowed"
            ? "Microphone permission was denied. Enable mic access or type below."
            : `Voice capture stopped (${ev.error}). You can type your command below.`
        );
      };

      recognition.onend = () => {
        setIsListeningVoice(false);
        setOrbState((cur) => (cur === "listening" ? "idle" : cur));
      };

      speechRecRef.current = recognition;
      setVoiceNotice(null);
      setIsListeningVoice(true);
      setOrbState("listening");
      recognition.start();
    } catch {
      setIsListeningVoice(false);
      setOrbState("idle");
      setVoiceNotice("Could not start microphone capture. Please type instead.");
    }
  };

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    dragMetaRef.current = {
      pointerId: e.pointerId,
      startClientX: e.clientX,
      startClientY: e.clientY,
      startBubbleX: position.x,
      startBubbleY: position.y,
      moved: false,
    };
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const meta = dragMetaRef.current;
    if (meta.pointerId !== e.pointerId) return;

    const dx = e.clientX - meta.startClientX;
    const dy = e.clientY - meta.startClientY;
    if (!meta.moved && Math.hypot(dx, dy) < 6) return;

    if (!meta.moved) {
      meta.moved = true;
      setIsDragging(true);
      setIsOpen(false);
    }

    const nextPos = clampBubblePosition(
      { x: meta.startBubbleX + dx, y: meta.startBubbleY + dy },
      BUBBLE_SIZE,
      viewport
    );
    setPosition(nextPos);

    const binCenter = computeBinCenter(viewport, BIN_BOTTOM_OFFSET, BIN_SIZE);
    const proximity = computeBinProximity(
      nextPos,
      BUBBLE_SIZE,
      binCenter,
      BIN_CAPTURE_RADIUS
    );
    setInBinZone(proximity.inCaptureZone);
    setBinScale(proximity.binScale);
  };

  const handlePointerUp = (e: React.PointerEvent<HTMLDivElement>) => {
    const meta = dragMetaRef.current;
    if (meta.pointerId !== e.pointerId) return;
    dragMetaRef.current.pointerId = null;

    if (!meta.moved) {
      setIsOpen((prev) => !prev);
      return;
    }

    const binCenter = computeBinCenter(viewport, BIN_BOTTOM_OFFSET, BIN_SIZE);
    const proximity = computeBinProximity(
      position,
      BUBBLE_SIZE,
      binCenter,
      BIN_CAPTURE_RADIUS
    );

    if (proximity.inCaptureZone) {
      dismissToBin(
        position.x + BUBBLE_SIZE / 2,
        position.y + BUBBLE_SIZE / 2
      );
      return;
    }

    setIsDragging(false);
    setInBinZone(false);
    setBinScale(1);
    setPosition((prev) =>
      snapBubbleToHorizontalEdge(prev, BUBBLE_SIZE, viewport)
    );
  };

  if (!isClient) return null;
  if (pathname === "/" || pathname === "/dashboard") return null;

  const isOnline = telemetry.status === "operational";
  const currentConfig = ORB_STATE_CONFIG[orbState];
  const panelWidth = Math.min(380, Math.max(290, viewport.width - 24));
  const panelLeft = Math.min(
    Math.max(12, position.x + BUBBLE_SIZE - panelWidth),
    Math.max(12, viewport.width - panelWidth - 12)
  );
  const openAbove = position.y > viewport.height * 0.48;
  const panelStyle: React.CSSProperties = openAbove
    ? {
        left: panelLeft,
        bottom: Math.max(16, viewport.height - position.y + 12),
        width: panelWidth,
      }
    : {
        left: panelLeft,
        top: Math.min(viewport.height - 320, position.y + BUBBLE_SIZE + 12),
        width: panelWidth,
      };

  return (
    <>
      {/* Full-screen Hydro Shatter Particle Canvas */}
      <canvas
        ref={shatterCanvasRef}
        className="fixed inset-0 z-[70] pointer-events-none"
        aria-hidden="true"
      />

      {/* Restore Bubble Pill when dismissed into Bin */}
      {isDismissed && (
        <button
          type="button"
          onClick={restoreBubble}
          aria-label="Restore Nimmy Hydro AI Assistant Bubble"
          className="fixed bottom-5 right-5 z-[60] inline-flex items-center gap-2 px-3.5 py-2 rounded-full bg-[#1a1033]/90 hover:bg-[#24164a] text-xs font-semibold text-sky-200 border border-sky-400/35 shadow-lg shadow-sky-500/20 backdrop-blur-xl transition-all cursor-pointer"
        >
          <Droplets className="w-3.5 h-3.5 text-sky-300 animate-pulse" />
          <span>Restore Nimmy Bubble</span>
        </button>
      )}

      {/* Drag-to-Bin Dismiss Target */}
      {!isDismissed && isDragging && (
        <div
          aria-label="Drag bubble here to dismiss"
          style={{
            bottom: BIN_BOTTOM_OFFSET,
            width: BIN_SIZE,
            height: BIN_SIZE,
            transform: `translateX(-50%) scale(${binScale})`,
          }}
          className={`fixed left-1/2 z-[62] rounded-full flex flex-col items-center justify-center border-2 backdrop-blur-xl transition-colors duration-150 pointer-events-none ${
            inBinZone
              ? "bg-rose-500/30 border-rose-400 text-rose-100 shadow-[0_0_32px_rgba(244,63,94,0.65)]"
              : "bg-[#191032]/85 border-white/25 text-zinc-200 shadow-lg"
          }`}
        >
          <Trash2 className="w-5 h-5" />
          <span className="text-[9px] font-bold uppercase tracking-wider mt-0.5">
            {inBinZone ? "Drop" : "Bin"}
          </span>
        </div>
      )}

      {/* AI Assistant Translucent Water-Glass Card with Peeking Hydro Slime */}
      {!isDismissed && isOpen && (
        <section
          aria-label="Nimmy Hydro Assistant Panel"
          style={panelStyle}
          className="fixed z-[64] flex flex-col overflow-visible"
        >
          {/* Peeking Nimmy Jadugar Water Slime with Gripping Paws (Image 1 & 2) */}
          <div className="relative flex justify-center -mb-[14px] z-20 pointer-events-none">
            <HydroSlimeMascot
              state={
                studioCfg.sleepMode && orbState === "idle"
                  ? "sleeping"
                  : orbState === "idle"
                  ? studioCfg.mood
                  : orbState
              }
              size={146}
              peeking
              showHat={hatOverride ?? orbState !== "idle"}
              hatMode={hatOverride !== null ? undefined : studioCfg.hat}
              slimeTheme={studioCfg.theme}
              eyeStyle={studioCfg.eyeStyle}
              animationSpeed={studioCfg.animationSpeed}
            />
          </div>

          {/* Translucent Glossy Ice-Blue Water-Glass Shell */}
          <div className="relative z-10 max-h-[68vh] flex flex-col rounded-[28px] border-2 border-sky-200/55 bg-gradient-to-b from-sky-400/30 via-sky-500/20 to-[#08172e]/90 text-white shadow-[0_22px_65px_rgba(14,165,233,0.38),inset_0_2px_14px_rgba(255,255,255,0.35)] backdrop-blur-2xl overflow-hidden">
            {/* Circular Blue Close Badge (Top-Right) */}
            <button
              type="button"
              onClick={() => setIsOpen(false)}
              title="Close panel"
              aria-label="Close Hydro Assistant panel"
              className="absolute top-2.5 right-2.5 z-30 w-7 h-7 rounded-full bg-sky-500/80 hover:bg-sky-400 border border-white/70 text-white flex items-center justify-center shadow-md cursor-pointer transition-colors"
            >
              <X className="w-3.5 h-3.5" />
            </button>

            {/* Compact Header Controls */}
            <div className="px-4 pt-3 pb-2 border-b border-white/15 flex items-center justify-between gap-2 pr-11">
              <div className="flex items-center gap-2 min-w-0">
                <span className="text-xs font-bold tracking-tight text-white truncate">
                  Nimmy Jadugar
                </span>
                <span
                  className={`inline-flex items-center gap-1 px-1.5 py-0.5 rounded-full text-[9px] font-mono ${
                    isOnline
                      ? "bg-emerald-400/25 text-emerald-100 border border-emerald-300/45"
                      : "bg-amber-400/25 text-amber-100 border border-amber-300/45"
                  }`}
                >
                  <span
                    className={`w-1.5 h-1.5 rounded-full ${
                      isOnline ? "bg-emerald-300" : "bg-amber-300"
                    }`}
                  />
                  {brainStatusLabel(telemetry.status)}
                </span>
              </div>

              <div className="flex items-center gap-1 shrink-0">
                <button
                  type="button"
                  onClick={() =>
                    setHatOverride((prev) =>
                      prev === null ? orbState === "idle" : !prev
                    )
                  }
                  title="Toggle Jadugar Wizard Hat"
                  className={`p-1.5 rounded-xl transition-colors cursor-pointer ${
                    (hatOverride ?? orbState !== "idle")
                      ? "text-amber-200 bg-amber-400/20"
                      : "text-sky-100/80 hover:text-white hover:bg-white/15"
                  }`}
                >
                  <Sparkles className="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  onClick={() => void refreshHealth()}
                  title="Refresh AI Brain connection"
                  className="p-1.5 rounded-xl text-sky-100/80 hover:text-white hover:bg-white/15 transition-colors cursor-pointer"
                >
                  <RefreshCw className="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  onClick={() => setMessages([DEFAULT_WELCOME_MESSAGE])}
                  title="Clear conversation history"
                  className="p-1.5 rounded-xl text-sky-100/80 hover:text-white hover:bg-white/15 transition-colors cursor-pointer"
                >
                  <Eraser className="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  onClick={() => setTtsEnabled((v) => !v)}
                  title={ttsEnabled ? "Mute voice reply" : "Enable voice reply"}
                  className="p-1.5 rounded-xl text-sky-100/80 hover:text-white hover:bg-white/15 transition-colors cursor-pointer"
                >
                  {ttsEnabled ? (
                    <Volume2 className="w-3.5 h-3.5" />
                  ) : (
                    <VolumeX className="w-3.5 h-3.5" />
                  )}
                </button>
                <button
                  type="button"
                  onClick={() =>
                    dismissToBin(
                      position.x + BUBBLE_SIZE / 2,
                      position.y + BUBBLE_SIZE / 2
                    )
                  }
                  title="Dissolve bubble to bin"
                  className="p-1.5 rounded-xl text-rose-200 hover:text-white hover:bg-rose-500/30 transition-colors cursor-pointer"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                </button>
              </div>
            </div>

            {/* 2x2 Frosted Pill Quick Action Grid (Image 1 & 2 style, wired to real Nimmy commands) */}
            <div className="px-3.5 pt-2.5 pb-2 grid grid-cols-2 gap-2">
              {QUICK_COMMANDS.map((item) => (
                <button
                  key={item.label}
                  type="button"
                  onClick={() => void handleSubmitText(item.command)}
                  className="px-3 py-2 rounded-full bg-white/90 hover:bg-white text-slate-900 border border-sky-200/80 shadow-sm text-[11px] font-semibold flex items-center justify-center gap-1.5 transition-all active:scale-95 cursor-pointer"
                >
                  <Droplets className="w-3 h-3 text-sky-600 shrink-0" />
                  <span className="truncate">{item.label}</span>
                </button>
              ))}
            </div>

            {/* Conversation Feed */}
            <div className="flex-1 overflow-y-auto px-3.5 py-2 space-y-2.5 min-h-[140px] max-h-[240px]">
              {messages.map((msg) => (
                <div
                  key={msg.id}
                  className={`flex flex-col ${
                    msg.role === "user" ? "items-end" : "items-start"
                  }`}
                >
                  <div
                    className={`max-w-[88%] rounded-2xl px-3 py-2 text-xs leading-relaxed ${
                      msg.role === "user"
                        ? "bg-sky-600 text-white shadow-sm rounded-br-sm"
                        : msg.error
                        ? "bg-rose-500/30 border border-rose-300/45 text-rose-50 rounded-bl-sm"
                        : "bg-[#071429]/65 border border-sky-200/25 text-slate-100 rounded-bl-sm"
                    }`}
                  >
                    <p>{msg.content}</p>

                    {msg.role === "assistant" && msg.id !== "hydro-welcome" && (
                      <div className="mt-1.5 flex items-center justify-between gap-2 text-[9px] font-mono text-sky-200/80">
                        <div className="flex items-center gap-1">
                          <Sparkles className="w-2.5 h-2.5 text-sky-300" />
                          <span>
                            {msg.offline
                              ? "Service unreachable"
                              : msg.error
                              ? "Request failed"
                              : "Message"}
                          </span>
                        </div>
                        <div className="flex items-center gap-1.5">
                          {(msg.offline || msg.error) && (
                            <button
                              type="button"
                              onClick={() => {
                                const lastUser = [...messages]
                                  .reverse()
                                  .find((m) => m.role === "user");
                                if (lastUser) void handleSubmitText(lastUser.content);
                              }}
                              className="inline-flex items-center gap-0.5 text-sky-200 hover:text-white cursor-pointer"
                            >
                              <RotateCcw className="w-2.5 h-2.5" />
                              <span>Retry</span>
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => {
                              void navigator.clipboard?.writeText(msg.content);
                              setCopiedId(msg.id);
                              setTimeout(
                                () => setCopiedId((c) => (c === msg.id ? null : c)),
                                1400
                              );
                            }}
                            title="Copy reply"
                            className="inline-flex items-center gap-0.5 text-sky-200/80 hover:text-white cursor-pointer"
                          >
                            {copiedId === msg.id ? (
                              <Check className="w-2.5 h-2.5 text-emerald-300" />
                            ) : (
                              <Copy className="w-2.5 h-2.5" />
                            )}
                          </button>
                        </div>
                      </div>
                    )}

                    {/* Controlled Tool Proposal Confirmation Gate */}
                    {(msg.proposals ?? []).map((proposal) => {
                      const pState =
                        msg.proposalStates?.[proposal.request_id] ?? "pending";
                      const feedback = msg.proposalFeedback?.[proposal.request_id];
                      return (
                        <div
                          key={proposal.request_id}
                          className="mt-2 p-2.5 rounded-xl bg-black/35 border border-amber-300/35 space-y-2"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span className="inline-flex items-center gap-1 text-[10px] font-bold text-amber-200 uppercase">
                              <ShieldAlert className="w-3 h-3" />
                              {proposal.tool_name}
                            </span>
                            <span className="text-[9px] font-mono text-sky-200/80">
                              {proposal.risk_level}
                            </span>
                          </div>
                          <p className="text-[11px] text-slate-100">
                            {proposal.summary}
                          </p>
                          {pState === "pending" ? (
                            <div className="flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() =>
                                  void handleConfirmProposal(msg.id, proposal)
                                }
                                className="flex-1 py-1 px-2 rounded-lg bg-emerald-500/30 hover:bg-emerald-500/45 text-emerald-100 border border-emerald-300/45 text-[10px] font-semibold cursor-pointer"
                              >
                                Confirm
                              </button>
                              <button
                                type="button"
                                onClick={() =>
                                  void handleCancelProposal(msg.id, proposal)
                                }
                                className="flex-1 py-1 px-2 rounded-lg bg-white/10 hover:bg-white/20 text-white border border-white/20 text-[10px] font-semibold cursor-pointer"
                              >
                                Cancel
                              </button>
                            </div>
                          ) : (
                            <div className={`flex items-center gap-1 text-[10px] font-medium ${pState === "executed" ? "text-emerald-100" : "text-amber-100"}`}>
                              {pState === "executed" && <CheckCircle2 className="w-3 h-3 text-emerald-300 shrink-0" />}
                              <span>{feedback ?? pState}</span>
                            </div>
                          )}
                          {pState === "cancel_unconfirmed" && (
                            <div className="flex flex-wrap gap-2">
                              <button type="button" onClick={() => void handleCancelProposal(msg.id, proposal)} className="min-h-11 px-3 rounded-lg border border-white/30 text-xs text-amber-100">Retry cancellation</button>
                              <button type="button" onClick={() => void handleCheckProposal(msg.id, proposal)} className="min-h-11 px-3 rounded-lg border border-white/30 text-xs text-amber-100">Check saved status</button>
                            </div>
                          )}
                        </div>
                      );
                    })}
                  </div>
                  <span className="text-[9px] text-sky-100/70 mt-1 px-1 font-mono">
                    {msg.timestamp}
                  </span>
                </div>
              ))}
              {isSending && (
                <div className="flex items-center gap-1.5 text-[11px] text-sky-100 px-1">
                  <BrainCircuit className="w-3.5 h-3.5 animate-spin" />
                  <span>Nimmy is thinking…</span>
                </div>
              )}
              <div ref={feedEndRef} />
            </div>

            {voiceNotice && (
              <div className="mx-3.5 mb-2 px-2.5 py-1.5 rounded-xl bg-amber-500/20 border border-amber-300/35 text-[10px] text-amber-100">
                {voiceNotice}
              </div>
            )}

            {/* Pill Input Bar ("Ask me anything..." style) */}
            <form
              onSubmit={(e) => {
                e.preventDefault();
                void handleSubmitText(input);
              }}
              className="mx-3 mb-2.5 px-2 py-1.5 rounded-full bg-white/90 border border-sky-200/80 shadow-md flex items-center gap-1.5"
            >
              <button
                type="button"
                onClick={toggleVoiceCapture}
                title={isListeningVoice ? "Stop voice input" : "Speak to Nimmy"}
                className={`w-8 h-8 rounded-full flex items-center justify-center transition-colors cursor-pointer shrink-0 ${
                  isListeningVoice
                    ? "bg-cyan-500 text-white animate-pulse"
                    : "bg-slate-100 text-slate-700 hover:bg-sky-100"
                }`}
              >
                {isListeningVoice ? (
                  <MicOff className="w-4 h-4" />
                ) : (
                  <Mic className="w-4 h-4" />
                )}
              </button>

              <input
                type="text"
                value={input}
                onChange={(e) => setInput(e.target.value)}
                placeholder="Ask me anything..."
                className="flex-1 bg-transparent px-2 py-1 text-xs text-slate-900 placeholder-slate-500 focus:outline-none"
              />

              <button
                type="submit"
                disabled={!input.trim() || isSending}
                aria-label="Send command"
                className="w-8 h-8 rounded-full bg-sky-500 hover:bg-sky-600 text-white flex items-center justify-center disabled:opacity-45 shadow-sm cursor-pointer shrink-0 transition-colors"
              >
                {isSending ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Send className="w-3.5 h-3.5" />
                )}
              </button>
            </form>

            {/* Footer Navigation */}
            <div className="px-4 py-2 border-t border-white/15 bg-black/25 flex items-center justify-between text-[10px] text-sky-100/75">
              <span>Alt+N • Drag bubble to bin to dismiss</span>
              <div className="flex items-center gap-3">
                <Link
                  href="/studio"
                  onClick={() => setIsOpen(false)}
                  className="text-sky-200 hover:text-white inline-flex items-center gap-0.5"
                >
                  <span>Studio</span>
                  <ExternalLink className="w-2.5 h-2.5" />
                </Link>
                <Link
                  href="/chat"
                  onClick={() => setIsOpen(false)}
                  className="text-sky-200 hover:text-white inline-flex items-center gap-0.5"
                >
                  <span>Full Chat</span>
                  <ExternalLink className="w-2.5 h-2.5" />
                </Link>
                <Link
                  href="/dashboard"
                  onClick={() => setIsOpen(false)}
                  className="text-sky-200 hover:text-white inline-flex items-center gap-0.5"
                >
                  <span>Console</span>
                  <ExternalLink className="w-2.5 h-2.5" />
                </Link>
              </div>
            </div>
          </div>
        </section>
      )}

      {/* Draggable Floating Nimmy Jadugar Hydro Slime Bubble */}
      {!isDismissed && (
        <div
          role="button"
          tabIndex={0}
          aria-label={`Open Nimmy Hydro AI Assistant (${currentConfig.label})`}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUp}
          onPointerCancel={handlePointerUp}
          onDoubleClick={() => {
            setIsOpen(false);
            router.push("/chat");
          }}
          onContextMenu={(e) => {
            e.preventDefault();
            setIsOpen(false);
            router.push("/studio");
          }}
          onMouseEnter={() => setIsHovering(true)}
          onMouseLeave={() => setIsHovering(false)}
          onKeyDown={(e) => {
            if (e.key === "Enter" || e.key === " ") {
              e.preventDefault();
              setIsOpen((v) => !v);
            }
          }}
          style={{
            left: position.x,
            top: position.y,
            width: bubbleDiameter,
            height: bubbleDiameter,
            touchAction: "none",
            transition: isDragging
              ? "none"
              : "left 260ms cubic-bezier(0.22, 1, 0.36, 1), top 260ms cubic-bezier(0.22, 1, 0.36, 1), transform 180ms ease",
            transform: inBinZone
              ? "scale(0.84)"
              : isHovering
              ? "scale(1.08)"
              : "scale(1)",
          }}
          className="fixed z-[65] rounded-full cursor-grab active:cursor-grabbing select-none focus:outline-none focus:ring-2 focus:ring-sky-400 flex items-center justify-center"
        >
          <HydroSlimeMascot
            state={
              studioCfg.sleepMode && orbState === "idle"
                ? "sleeping"
                : orbState === "idle"
                ? studioCfg.mood
                : orbState
            }
            size={bubbleDiameter}
            showHat={hatOverride ?? (orbState !== "idle" || isHovering || isOpen)}
            hatMode={hatOverride !== null ? undefined : studioCfg.hat}
            slimeTheme={studioCfg.theme}
            eyeStyle={studioCfg.eyeStyle}
            animationSpeed={studioCfg.animationSpeed}
            inBinZone={inBinZone}
          />
          <span
            className="absolute bottom-1 right-1 w-3 h-3 rounded-full border-2 border-[#060a14] shadow-sm"
            style={{ backgroundColor: currentConfig.primaryColor }}
          />
        </div>
      )}
    </>
  );
}
