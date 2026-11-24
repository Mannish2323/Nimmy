"use client";

import React, { useState, useCallback, useEffect, useRef } from "react";
import Link from "next/link";
import {
  Send,
  Copy,
  RefreshCw,
  Trash2,
  Edit3,
  Sparkles,
  Wand2,
  MessageCircle,
  Loader2,
  X,
  Mic,
  MicOff,
} from "lucide-react";
import { sendChatMessage } from "@/lib/api";
import type { ChatMessage } from "@/lib/api";
import { JadugarButton, JadugarCard } from "@/components/JadugarComponents";

export default function AIChat() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [input, setInput] = useState("");
  const [isSending, setIsSending] = useState(false);
  const [sessionId] = useState(() => `web-${Date.now()}`);
  const [isListening, setIsListening] = useState(false);
  const messagesEndRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages]);

  const lastUserMsgIndex = useCallback((): number => {
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role === "user") return i;
    }
    return -1;
  }, [messages]);

  const sendMessage = useCallback(async (e: React.FormEvent) => {
    e.preventDefault();
    if (!input.trim() || isSending) return;

    const userMessage: ChatMessage = {
      role: "user",
      content: input.trim(),
      timestamp: new Date().toISOString(),
      messageId: `msg-${Date.now()}`,
    };

    setMessages((prev) => [...prev, userMessage]);
    setInput("");
    setIsSending(true);

    try {
      const response = await sendChatMessage(
        [...messages, userMessage],
        sessionId
      );

      const assistantMessage: ChatMessage = {
        role: "assistant",
        content: response.reply,
        timestamp: response.timestamp,
        messageId: `msg-${Date.now() + 1}`,
      };

      setMessages((prev) => [...prev, assistantMessage]);
    } catch (error) {
      setMessages((prev) => [
        ...prev,
        {
          role: "assistant",
          content:
            "Nimmy is having trouble connecting right now. Please try again shortly.",
          timestamp: new Date().toISOString(),
          messageId: `msg-error-${Date.now()}`,
        },
      ]);
    } finally {
      setIsSending(false);
    }
  }, [input, isSending, messages, sessionId]);

  const handleCopy = (text: string) => {
    navigator.clipboard.writeText(text);
  };

  const handleRegenerate = async (e: React.MouseEvent, index: number) => {
    e.preventDefault();
    const lastUserIdx = lastUserMsgIndex();
    if (lastUserIdx < 0) return;

    setIsSending(true);
    try {
      const response = await sendChatMessage(
        messages.slice(0, lastUserIdx + 1),
        sessionId
      );

      setMessages((prev) => [
        ...prev.slice(0, lastUserIdx + 1),
        {
          role: "assistant",
          content: response.reply,
          timestamp: response.timestamp,
          messageId: `msg-regen-${Date.now()}`,
        },
        ...prev.slice(lastUserIdx + 2),
      ]);
    } finally {
      setIsSending(false);
    }
  };

  const handleEdit = (index: number) => {
    const msg = messages[index];
    if (!msg || msg.role !== "user") return;
    const newText = window.prompt("Edit your message:", msg.content);
    if (newText !== null && newText.trim()) {
      setMessages((prev) => {
        const next = [...prev];
        next[index] = { ...next[index], content: newText.trim() };
        return next;
      });
    }
  };

  const handleDelete = (index: number) => {
    setMessages((prev) => prev.filter((_, i) => i !== index));
  };

  const handleNewConversation = () => {
    setMessages([]);
    setInput("");
  };

  const handleDeleteConversation = () => {
    if (window.confirm("Delete this conversation?")) {
      setMessages([]);
      setInput("");
    }
  };

  const handleRenameConversation = () => {
    const name = window.prompt("Rename conversation:");
    if (name) {
      console.log("Renamed to:", name);
    }
  };

  const handleToggleListening = () => {
    setIsListening(!isListening);
  };

  return (
    <div className="relative min-h-screen flex flex-col bg-midnight-purple text-cream-paper overflow-hidden magical-canvas">
      <Link href="/" className="fixed top-4 left-4 z-50">
        <button className="magical-card px-4 py-2 rounded-xl text-midnight-purple font-bold hover:bg-magical-purple/10 transition-all">
          ← Back to Home
        </button>
      </Link>

      <div className="flex-1 flex flex-col max-w-4xl mx-auto w-full p-4 sm:p-6 lg:p-8">
        {/* Header */}
        <div className="mb-8 flex flex-col items-center text-center">
          <div className="w-16 h-16 rounded-2xl bg-cream-paper border border-magical-purple/30 flex items-center justify-center mb-4">
            <Wand2 className="w-8 h-8 text-magical-purple animate-float" />
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-midnight-purple mb-2 font-magical">
            AI Chat with Nimmy
          </h1>
          <p className="text-lavender/90 text-sm">
            Your magical wizard companion is listening
          </p>
        </div>

        {/* Messages Area */}
        <div className="flex-1 overflow-y-auto space-y-4 pr-2 scroll-smooth">
          {messages.length === 0 ? (
            <div className="flex flex-col items-center justify-center h-full text-center py-20">
              <Sparkles className="w-12 h-12 text-magical-purple/40 mb-4 animate-sparkle" />
              <h3 className="text-lg font-bold text-midnight-purple font-magical">
                Start a new conversation
              </h3>
              <p className="text-midnight-purple/80 text-sm mt-2 max-w-xs">
                Ask Nimmy anything — set reminders, write stories, translate,
                or just say hello!
              </p>
            </div>
          ) : (
            messages.map((msg, idx) => (
              <div
                key={msg.messageId || idx}
                className={`flex ${
                  msg.role === "user" ? "justify-end" : "justify-start"
                }`}
              >
                <div
                  className={`max-w-[85%] rounded-2xl p-4 ${
                    msg.role === "user"
                      ? "bg-golden-accent text-midnight-purple rounded-tr-none"
                      : "magical-card text-midnight-purple rounded-tl-none"
                  }`}
                >
                  <div className="flex items-start gap-2">
                    {msg.role === "user" ? (
                      <>
                        <span className="text-sm font-bold">{msg.content}</span>
                        <span className="text-xs text-midnight-purple/60 ml-1 mt-0.5">
                          {new Date(msg.timestamp || Date.now()).toLocaleTimeString(
                            [],
                            { hour: "2-digit", minute: "2-digit" }
                          )}
                        </span>
                      </>
                    ) : (
                      <>
                        <span className="text-sm">{msg.content}</span>
                        <div className="flex items-center gap-1 mt-2">
                          <button
                            onClick={(e) => {
                              e.stopPropagation();
                              handleCopy(msg.content);
                            }}
                            className="p-1 rounded hover:bg-magical-purple/20 transition-colors"
                            title="Copy"
                          >
                            <Copy className="w-3 h-3 text-magical-purple" />
                          </button>
                          <button
                            onClick={(e) => handleRegenerate(e, idx)}
                            className="p-1 rounded hover:bg-magical-purple/20 transition-colors"
                            title="Regenerate"
                          >
                            <RefreshCw className="w-3 h-3 text-magical-purple" />
                          </button>
                        </div>
                      </>
                    )}
                  </div>
                  {msg.role === "assistant" && (
                    <div className="flex items-center gap-1 mt-3">
                      <button
                        onClick={(e) => {
                          e.stopPropagation();
                          handleEdit(idx);
                        }}
                        className="p-1 text-midnight-purple/60 hover:text-magical-purple transition-colors"
                        title="Edit"
                      >
                        <Edit3 className="w-3 h-3" />
                      </button>
                      <button
                        onClick={(e) => {
                          e.stopPropagation();
                          handleDelete(idx);
                        }}
                        className="p-1 text-midnight-purple/60 hover:text-red-500 transition-colors"
                        title="Delete"
                      >
                        <Trash2 className="w-3 h-3" />
                      </button>
                    </div>
                  )}
                </div>
              </div>
            ))
          )}
          <div ref={messagesEndRef} />
        </div>

        {/* Input Area */}
        <div className="mt-6 rounded-2xl border border-magical-purple/30 bg-cream-paper p-3 shadow-lg shadow-magical-purple/10">
          <form onSubmit={sendMessage} className="flex items-end gap-3">
            <div className="relative flex-1">
              <textarea
                value={input}
                onChange={(e) => setInput(e.target.value)}
                placeholder="Ask Nimmy anything..."
                rows={1}
                maxRows={4}
                className="flex-1 resize-none bg-transparent border-none text-midnight-purple placeholder-text-midnight-purple/50 text-sm font-medium focus:ring-0 outline-none min-h-[48px]"
              />
              <button
                type="button"
                onClick={handleToggleListening}
                className="absolute right-3 top-3 p-2 rounded-lg hover:bg-magical-purple/20 transition-colors"
                title={isListening ? "Stop listening" : "Start listening"}
              >
                {isListening ? (
                  <MicOff className="w-4 h-4 text-pink" />
                ) : (
                  <Mic className="w-4 h-4 text-magical-purple" />
                )}
              </button>
            </div>
            <button
              type="submit"
              disabled={isSending || !input.trim()}
              className="w-12 h-12 rounded-xl bg-magical-purple text-soft-white flex items-center justify-center hover:bg-magical-purple/90 transition-all disabled:opacity-50 disabled:cursor-not-allowed shadow-lg shadow-magical-purple/30"
            >
              {isSending ? (
                <Loader2 className="w-5 h-5 animate-spin" />
              ) : (
                <Send className="w-5 h-5" />
              )}
            </button>
          </form>
        </div>

        {/* Conversation Actions */}
        <div className="mt-4 flex justify-between items-center">
          <div className="flex items-center gap-2 text-xs text-lavender/70">
            <span className="flex items-center gap-1">
              <div className="w-2 h-2 rounded-full bg-magical-purple animate-pulse" />
              Nimmy is online
            </span>
          </div>
          <div className="flex items-center gap-2">
            <button
              onClick={handleNewConversation}
              className="p-2 rounded-lg hover:bg-magical-purple/20 transition-colors text-lavender/80 hover:text-magical-purple"
              title="New conversation"
            >
              <Sparkles className="w-4 h-4" />
            </button>
            <button
              onClick={handleDeleteConversation}
              className="p-2 rounded-lg hover:bg-red-500/20 transition-colors text-red-500/80 hover:text-red-500"
              title="Delete conversation"
            >
              <Trash2 className="w-4 h-4" />
            </button>
            <button
              onClick={handleRenameConversation}
              className="p-2 rounded-lg hover:bg-magical-purple/20 transition-colors text-lavender/80 hover:text-magical-purple"
              title="Rename"
            >
              <Edit3 className="w-4 h-4" />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
