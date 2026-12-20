"use client";

import React, { useState, useCallback, useEffect, useRef } from "react";
import Link from "next/link";
import {
  Send,
  Copy,
  RefreshCw,
  Trash2,
  Sparkles,
  Wand2,
  Loader2,
  Mic,
  MicOff,
  CheckCircle2,
  XCircle,
  Volume2,
  VolumeX,
  ThumbsDown,
  ShieldCheck,
} from "lucide-react";
import {
  sendChatMessage,
  executeToolProposal,
  cancelToolProposal,
  checkToolProposalOutcome,
  type ChatMessage,
  type ToolProposal,
} from "@/lib/api";
import { NimmyFeedbackModal } from "@/components/NimmyFeedbackModal";

interface ProposalStatusMap {
  [requestId: string]: {
    state: "pending" | "working" | "executed" | "cancelled" | "error" | "cancel_unconfirmed";
    detail?: string;
  };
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

type SpeechRecognitionConstructor = new () => SpeechRecognitionInstance;

export default function AIChat() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [input, setInput] = useState("");
  const [isSending, setIsSending] = useState(false);
  const [sessionId, setSessionId] = useState(() => `web-${Date.now()}`);
  const [isListening, setIsListening] = useState(false);
  const [ttsEnabled, setTtsEnabled] = useState(false);
  const [voiceNotice, setVoiceNotice] = useState<string | null>(null);
  const [proposalStatuses, setProposalStatuses] = useState<ProposalStatusMap>({});
  const [feedbackModalOpen, setFeedbackModalOpen] = useState(false);
  const [targetFeedbackMsg, setTargetFeedbackMsg] = useState({ id: "", text: "" });
  const messagesEndRef = useRef<HTMLDivElement>(null);
  const recognitionRef = useRef<SpeechRecognitionInstance | null>(null);
  const proposalRequestsRef = useRef(new Set<string>());

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages]);

  const speakText = useCallback(
    (text: string) => {
      if (!ttsEnabled || typeof window === "undefined" || !("speechSynthesis" in window)) {
        return;
      }
      window.speechSynthesis.cancel();
      const utter = new SpeechSynthesisUtterance(text);
      utter.rate = 0.96;
      window.speechSynthesis.speak(utter);
    },
    [ttsEnabled]
  );

  const dispatchPrompt = useCallback(
    async (text: string) => {
      const trimmed = text.trim();
      if (!trimmed || isSending) return;

      const userMessage: ChatMessage = {
        role: "user",
        content: trimmed,
        timestamp: new Date().toISOString(),
        messageId: `msg-${Date.now()}`,
      };

      const nextHistory = [...messages, userMessage];
      setMessages(nextHistory);
      setInput("");
      setIsSending(true);

      try {
        const response = await sendChatMessage(nextHistory, sessionId);
        const proposals = response.tool_proposals || [];
        if (proposals.length > 0) {
          setProposalStatuses((prev) => {
            const copy = { ...prev };
            for (const p of proposals) {
              copy[p.request_id] = { state: "pending" };
            }
            return copy;
          });
        }

        const assistantMessage: ChatMessage = {
          role: "assistant",
          content: response.reply,
          timestamp: response.timestamp,
          messageId: `msg-${Date.now() + 1}`,
          intent: response.intent,
          toolProposals: proposals,
          clarification: response.clarification,
        };

        setMessages((prev) => [...prev, assistantMessage]);
        speakText(response.reply);
      } catch {
        setMessages((prev) => [
          ...prev,
          {
            role: "assistant",
            content:
              "Nimmy could not reach the AI Brain service. Check that FastAPI is running and try again.",
            timestamp: new Date().toISOString(),
            messageId: `msg-error-${Date.now()}`,
          },
        ]);
      } finally {
        setIsSending(false);
      }
    },
    [isSending, messages, sessionId, speakText]
  );

  const sendMessage = useCallback(
    async (e: React.FormEvent) => {
      e.preventDefault();
      await dispatchPrompt(input);
    },
    [dispatchPrompt, input]
  );

  const handleConfirmProposal = async (proposal: ToolProposal) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setProposalStatuses((prev) => ({ ...prev, [proposal.request_id]: { state: "working", detail: "Submitting the reviewed action…" } }));
    try {
      const res = await executeToolProposal({
        request_id: proposal.request_id,
        tool_name: proposal.tool_name,
        arguments: proposal.arguments,
        arguments_hash: proposal.arguments_hash,
        confirmed: true,
        source: "text",
      });
      setProposalStatuses((prev) => ({
        ...prev,
        [proposal.request_id]: {
          state: res.success ? "executed" : "error",
          detail: res.message,
        },
      }));
      speakText(res.message);
    } catch (err: unknown) {
      const detail = err instanceof Error ? err.message : "Execution failed.";
      setProposalStatuses((prev) => ({
        ...prev,
        [proposal.request_id]: {
          state: "error",
          detail,
        },
      }));
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }
  };

  const handleCancelProposal = async (proposal: ToolProposal) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setProposalStatuses((prev) => ({ ...prev, [proposal.request_id]: { state: "working", detail: "Waiting for cancellation confirmation…" } }));
    try {
      const result = await cancelToolProposal({
        request_id: proposal.request_id,
        tool_name: proposal.tool_name,
        reason: "user_cancelled_in_chat",
      });
      setProposalStatuses((prev) => ({
        ...prev,
        [proposal.request_id]: { state: result.synced ? "cancelled" : "cancel_unconfirmed", detail: result.message },
      }));
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }
  };

  const handleCheckProposal = async (proposal: ToolProposal) => {
    if (proposalRequestsRef.current.has(proposal.request_id)) return;
    proposalRequestsRef.current.add(proposal.request_id);
    setProposalStatuses((prev) => ({ ...prev, [proposal.request_id]: { state: "working", detail: "Checking this review's saved status…" } }));
    try {
      const outcome = await checkToolProposalOutcome(proposal);
      setProposalStatuses((prev) => ({
        ...prev,
        [proposal.request_id]: {
          state: outcome.state === "executed" || outcome.state === "cancelled" ? outcome.state : outcome.state === "failed" ? "error" : "cancel_unconfirmed",
          detail: outcome.message,
        },
      }));
    } finally {
      proposalRequestsRef.current.delete(proposal.request_id);
    }
  };

  const handleCopy = (text: string) => {
    navigator.clipboard?.writeText(text);
  };

  const handleRegenerate = async () => {
    let lastUserIdx = -1;
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role === "user") {
        lastUserIdx = i;
        break;
      }
    }
    if (lastUserIdx < 0 || isSending) return;
    setIsSending(true);
    try {
      const slice = messages.slice(0, lastUserIdx + 1);
      const response = await sendChatMessage(slice, sessionId);
      setMessages([
        ...slice,
        {
          role: "assistant",
          content: response.reply,
          timestamp: response.timestamp,
          messageId: `msg-regen-${Date.now()}`,
          intent: response.intent,
          toolProposals: response.tool_proposals || [],
        },
      ]);
    } finally {
      setIsSending(false);
    }
  };

  const handleDelete = (index: number) => {
    setMessages((prev) => prev.filter((_, i) => i !== index));
  };

  const handleNewConversation = () => {
    setMessages([]);
    setInput("");
    setProposalStatuses({});
    setSessionId(`web-${Date.now()}`);
  };

  const handleToggleListening = () => {
    setVoiceNotice(null);
    if (typeof window === "undefined") return;
    const win = window as unknown as {
      SpeechRecognition?: SpeechRecognitionConstructor;
      webkitSpeechRecognition?: SpeechRecognitionConstructor;
    };
    const SpeechRec = win.SpeechRecognition || win.webkitSpeechRecognition;
    if (!SpeechRec) {
      setVoiceNotice(
        "Browser speech recognition is unavailable here. Type your request below."
      );
      return;
    }

    if (isListening && recognitionRef.current) {
      recognitionRef.current.stop();
      setIsListening(false);
      return;
    }

    const rec = new SpeechRec();
    rec.lang = "en-IN";
    rec.interimResults = true;
    rec.continuous = false;
    rec.onresult = (event) => {
      let transcript = "";
      for (let i = 0; i < event.results.length; i++) {
        transcript += event.results[i][0].transcript;
      }
      setInput(transcript);
      if (event.results[event.results.length - 1]?.isFinal) {
        setIsListening(false);
        dispatchPrompt(transcript);
      }
    };
    rec.onerror = () => {
      setIsListening(false);
      setVoiceNotice("Could not capture microphone audio. Check permissions or type instead.");
    };
    rec.onend = () => setIsListening(false);

    recognitionRef.current = rec;
    setIsListening(true);
    rec.start();
  };

  const quickPrompts = [
    "What should I do now?",
    "Plan my day",
    "What happened today?",
    "Remind me tomorrow at 9 AM to review goals",
    "Remember this: I prefer morning deep work",
  ];

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <div className="fixed top-4 left-4 right-4 z-50 flex items-center justify-between pointer-events-none">
        <Link href="/" className="pointer-events-auto">
          <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all cursor-pointer">
            ← Back to Home
          </button>
        </Link>
        <Link href="/dashboard" className="pointer-events-auto">
          <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all cursor-pointer">
            Control Center →
          </button>
        </Link>
      </div>

      <div className="flex-1 flex flex-col max-w-4xl mx-auto w-full p-4 sm:p-6 lg:p-8 pt-16">
        <div className="mb-6 flex flex-col items-center text-center">
          <div className="w-14 h-14 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-3">
            <Wand2 className="w-7 h-7 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple mb-1 font-magical">
            AI Chat with Nimmy
          </h1>
          <p className="text-lavender/90 text-sm">
            Multilingual reasoning, memory retrieval, and confirmation-gated tools
          </p>
        </div>

        {/* Messages Area */}
        <div className="flex-1 overflow-y-auto space-y-4 pr-2 scroll-smooth">
          {messages.length === 0 ? (
            <div className="flex flex-col items-center justify-center text-center py-12">
              <Sparkles className="w-12 h-12 text-magical-purple/40 mb-4 animate-sparkle" />
              <h3 className="text-lg font-bold text-midnight-purple font-magical">
                Start a conversation with Nimmy
              </h3>
              <p className="text-midnight-purple/80 text-sm mt-2 max-w-md">
                Speak or type in English, Hindi, or Hinglish. All tasks, reminders,
                and memories require your confirmation before saving.
              </p>
              <div className="mt-6 flex flex-wrap justify-center gap-2 max-w-2xl">
                {quickPrompts.map((prompt) => (
                  <button
                    key={prompt}
                    type="button"
                    onClick={() => dispatchPrompt(prompt)}
                    className="px-3.5 py-2 rounded-xl bg-cream-paper border border-magical-purple/30 text-xs font-semibold text-midnight-purple hover:border-magical-purple transition-all cursor-pointer"
                  >
                    {prompt}
                  </button>
                ))}
              </div>
            </div>
          ) : (
            messages.map((msg, idx) => (
              <div
                key={msg.messageId || idx}
                className={`flex ${msg.role === "user" ? "justify-end" : "justify-start"}`}
              >
                <div
                  className={`max-w-[85%] rounded-2xl p-4 space-y-2 ${
                    msg.role === "user"
                      ? "bg-golden-accent text-midnight-purple rounded-tr-none"
                      : "magical-card text-midnight-purple rounded-tl-none"
                  }`}
                >
                  <div className="whitespace-pre-wrap text-sm leading-relaxed">
                    {msg.content}
                  </div>

                  {/* Controlled Tool Proposals requiring user confirmation */}
                  {msg.toolProposals &&
                    msg.toolProposals.map((prop) => {
                      const status = proposalStatuses[prop.request_id] || {
                        state: "pending",
                      };
                      return (
                        <div
                          key={prop.request_id}
                          className="mt-2 p-3 rounded-xl bg-midnight-purple/5 border border-magical-purple/30 space-y-2"
                        >
                          <div className="flex items-center justify-between text-xs font-bold text-magical-purple">
                            <span className="flex items-center gap-1.5">
                              <ShieldCheck className="w-4 h-4" />
                              Proposed: {prop.tool_name.replace(/_/g, " ")}
                            </span>
                            <span className="uppercase text-[10px] px-2 py-0.5 rounded bg-magical-purple/10">
                              {prop.risk_level}
                            </span>
                          </div>
                          <p className="text-xs text-midnight-purple/80">
                            {prop.summary}
                          </p>
                          {status.state === "pending" ? (
                            <div className="flex items-center gap-2 pt-1">
                              <button
                                type="button"
                                onClick={() => handleConfirmProposal(prop)}
                                className="px-3 py-1.5 rounded-lg bg-magical-purple text-white text-xs font-bold hover:opacity-90 cursor-pointer flex items-center gap-1"
                              >
                                <CheckCircle2 className="w-3.5 h-3.5" />
                                Confirm & Execute
                              </button>
                              <button
                                type="button"
                                onClick={() => handleCancelProposal(prop)}
                                className="px-3 py-1.5 rounded-lg border border-midnight-purple/25 text-midnight-purple text-xs font-semibold hover:bg-midnight-purple/5 cursor-pointer flex items-center gap-1"
                              >
                                <XCircle className="w-3.5 h-3.5" />
                                Cancel
                              </button>
                            </div>
                          ) : (
                            <div
                              className={`text-xs font-semibold ${
                                status.state === "executed"
                                  ? "text-emerald-700"
                                  : status.state === "cancelled" || status.state === "working"
                                  ? "text-midnight-purple/60"
                                  : "text-red-600"
                              }`}
                            >
                              {status.detail}
                            </div>
                          )}
                          {status.state === "cancel_unconfirmed" && (
                            <div className="flex flex-wrap gap-2">
                              <button type="button" onClick={() => handleCancelProposal(prop)} className="min-h-11 px-3 rounded-lg border border-midnight-purple/25 text-xs font-semibold">Retry cancellation</button>
                              <button type="button" onClick={() => handleCheckProposal(prop)} className="min-h-11 px-3 rounded-lg border border-midnight-purple/25 text-xs font-semibold">Check saved status</button>
                            </div>
                          )}
                        </div>
                      );
                    })}

                  {msg.role === "assistant" && (
                    <div className="flex items-center gap-2 pt-1 text-midnight-purple/60">
                      <button
                        type="button"
                        onClick={() => handleCopy(msg.content)}
                        className="p-1 rounded hover:bg-magical-purple/15"
                        title="Copy"
                      >
                        <Copy className="w-3.5 h-3.5 text-magical-purple" />
                      </button>
                      <button
                        type="button"
                        onClick={handleRegenerate}
                        className="p-1 rounded hover:bg-magical-purple/15"
                        title="Regenerate"
                      >
                        <RefreshCw className="w-3.5 h-3.5 text-magical-purple" />
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setTargetFeedbackMsg({
                            id: msg.messageId || `m-${idx}`,
                            text: msg.content,
                          });
                          setFeedbackModalOpen(true);
                        }}
                        className="p-1 rounded hover:bg-red-500/15 flex items-center gap-1 text-[11px] font-semibold"
                        title="Nimmy Galat Hai (Correct Nimmy)"
                      >
                        <ThumbsDown className="w-3.5 h-3.5 text-red-500" />
                        <span>Correct</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => handleDelete(idx)}
                        className="p-1 rounded hover:bg-red-500/15 ml-auto"
                        title="Remove from view"
                      >
                        <Trash2 className="w-3.5 h-3.5 text-red-500/70" />
                      </button>
                    </div>
                  )}
                </div>
              </div>
            ))
          )}
          <div ref={messagesEndRef} />
        </div>

        {voiceNotice && (
          <div className="mt-2 px-3 py-2 rounded-xl bg-amber-100 text-amber-900 text-xs font-medium">
            {voiceNotice}
          </div>
        )}

        {/* Input Area */}
        <div className="mt-4 rounded-2xl border border-magical-purple/30 bg-cream-paper p-3 shadow-lg shadow-magical-purple/10">
          <form onSubmit={sendMessage} className="flex items-end gap-3">
            <div className="relative flex-1 flex items-center">
              <textarea
                value={input}
                onChange={(e) => setInput(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" && !e.shiftKey) {
                    e.preventDefault();
                    dispatchPrompt(input);
                  }
                }}
                placeholder="Ask Nimmy anything in English, Hindi, or Hinglish..."
                rows={1}
                className="w-full resize-none bg-transparent border-none text-midnight-purple placeholder-midnight-purple/50 text-sm font-medium focus:ring-0 outline-none min-h-[44px] pr-12 py-2"
              />
              <button
                type="button"
                onClick={handleToggleListening}
                className="absolute right-2 p-2 rounded-lg hover:bg-magical-purple/20 transition-colors cursor-pointer"
                title={isListening ? "Stop voice capture" : "Speak"}
              >
                {isListening ? (
                  <MicOff className="w-4 h-4 text-red-500" />
                ) : (
                  <Mic className="w-4 h-4 text-magical-purple" />
                )}
              </button>
            </div>
            <button
              type="submit"
              disabled={isSending || !input.trim()}
              className="w-11 h-11 rounded-xl bg-magical-purple text-soft-white flex items-center justify-center hover:opacity-90 transition-all disabled:opacity-50 cursor-pointer"
            >
              {isSending ? (
                <Loader2 className="w-5 h-5 animate-spin" />
              ) : (
                <Send className="w-5 h-5" />
              )}
            </button>
          </form>
        </div>

        {/* Conversation Footer */}
        <div className="mt-3 flex justify-between items-center text-xs text-lavender/80">
          <button
            type="button"
            onClick={() => setTtsEnabled((v) => !v)}
            className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-white/10 hover:bg-white/20 cursor-pointer"
          >
            {ttsEnabled ? (
              <Volume2 className="w-3.5 h-3.5" />
            ) : (
              <VolumeX className="w-3.5 h-3.5" />
            )}
            <span>{ttsEnabled ? "Voice readout ON" : "Voice readout OFF"}</span>
          </button>

          <button
            type="button"
            onClick={handleNewConversation}
            className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-white/10 hover:bg-white/20 cursor-pointer"
          >
            <Sparkles className="w-3.5 h-3.5" />
            <span>New Session</span>
          </button>
        </div>
      </div>

      <NimmyFeedbackModal
        isOpen={feedbackModalOpen}
        onClose={() => setFeedbackModalOpen(false)}
        messageText={targetFeedbackMsg.text}
        messageId={targetFeedbackMsg.id}
        onCorrectionApplied={(ack) => {
          setMessages((prev) => [
            ...prev,
            {
              role: "assistant",
              content: ack,
              timestamp: new Date().toISOString(),
              messageId: `corr-${Date.now()}`,
              intent: "correction",
            },
          ]);
        }}
      />
    </div>
  );
}
