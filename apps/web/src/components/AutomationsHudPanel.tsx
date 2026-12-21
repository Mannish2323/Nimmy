"use client";

import React, { useState } from "react";
import {
  CheckCircle2,
  Clock,
  Globe,
  Pause,
  Play,
  Plus,
  ShieldCheck,
  Terminal,
  Trash2,
  XCircle,
} from "lucide-react";
import {
  createAutomation,
  deleteAutomation,
  discoverMcpTools,
  pauseAutomation,
  previewSkillToml,
  proposeMcpTool,
  resumeAutomation,
  runDueAutomations,
  type AutomationRule,
  type McpToolDescriptor,
  type ToolProposal,
} from "@/lib/api";

const SAMPLE_SKILL_TOML = `[skill]
name = "memory_task_followup"
version = "0.1.0"
description = "Search memory context and propose a follow-up task"

[[skill.steps]]
tool_name = "search_memory"
arguments_template = '{{"query": "{topic}", "limit": 3}}'
output_key = "memory_hits"

[[skill.steps]]
tool_name = "create_task"
arguments_template = '{{"title": "Follow up on {topic}", "priority": "medium"}}'
output_key = "task_proposal"`;

export interface AutomationsHudPanelProps {
  automations: AutomationRule[];
  proposalStates: Record<
    string,
    { state: "pending" | "working" | "executed" | "cancelled" | "error" | "cancel_unconfirmed"; note?: string }
  >;
  onConfirmProposal: (prop: ToolProposal) => Promise<void>;
  onCancelProposal: (prop: ToolProposal) => Promise<void>;
  onCheckProposal: (prop: ToolProposal) => Promise<void>;
  onRefresh: () => Promise<void>;
}

export default function AutomationsHudPanel({
  automations,
  proposalStates,
  onConfirmProposal,
  onCancelProposal,
  onCheckProposal,
  onRefresh,
}: AutomationsHudPanelProps) {
  const [name, setName] = useState("");
  const [triggerType, setTriggerType] = useState<AutomationRule["trigger_type"]>("interval");
  const [intervalSec, setIntervalSec] = useState("300");
  const [dailyTime, setDailyTime] = useState("08:30");
  const [actionType, setActionType] = useState<AutomationRule["action_type"]>("daily_briefing");
  const [proposalTitle, setProposalTitle] = useState("Review daily priorities");
  const [statusMsg, setStatusMsg] = useState<string | null>(null);
  const [generatedProposals, setGeneratedProposals] = useState<ToolProposal[]>([]);

  // TOML Skill Runner state
  const [skillToml, setSkillToml] = useState(SAMPLE_SKILL_TOML);
  const [skillTopic, setSkillTopic] = useState("Nimmy");
  const [skillOutput, setSkillOutput] = useState<string | null>(null);

  // SSRF-checked MCP discovery state
  const [mcpUrl, setMcpUrl] = useState("");
  const [mcpServerName, setMcpServerName] = useState("external_mcp");
  const [mcpTools, setMcpTools] = useState<McpToolDescriptor[]>([]);
  const [mcpError, setMcpError] = useState<string | null>(null);

  const handleCreateRule = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) return;
    setStatusMsg(null);
    try {
      const triggerConfig =
        triggerType === "interval"
          ? { seconds: Math.max(10, Number.parseInt(intervalSec, 10) || 60) }
          : triggerType === "daily_time"
          ? { time: dailyTime, timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC" }
          : { run_at: new Date(Date.now() + 60000).toISOString() };

      const actionConfig =
        actionType === "propose_tool"
          ? {
              tool_name: "create_task",
              arguments: { title: proposalTitle.trim() || "Scheduled task", priority: "medium" },
              summary: `Scheduled proposal: ${proposalTitle.trim() || "Scheduled task"}`,
            }
          : actionType === "skill"
          ? { toml: skillToml, variables: { topic: skillTopic } }
          : {};

      await createAutomation({
        name: name.trim(),
        trigger_type: triggerType,
        trigger_config: triggerConfig,
        action_type: actionType,
        action_config: actionConfig,
      });
      setName("");
      setStatusMsg("Automation rule persisted.");
      await onRefresh();
    } catch (err: unknown) {
      setStatusMsg(err instanceof Error ? err.message : "Failed to create automation.");
    }
  };

  const handleRunDue = async () => {
    setStatusMsg(null);
    try {
      const res = await runDueAutomations();
      const props = res.runs.flatMap((r) => r.proposals || []);
      if (props.length > 0) {
        setGeneratedProposals((prev) => [...props, ...prev]);
      }
      setStatusMsg(`Evaluated due rules: ${res.executed_count} executed.`);
      await onRefresh();
    } catch (err: unknown) {
      setStatusMsg(err instanceof Error ? err.message : "Failed to run due automations.");
    }
  };

  const handleRunSkill = async () => {
    setSkillOutput(null);
    try {
      const res = await previewSkillToml(skillToml, { topic: skillTopic });
      setSkillOutput(JSON.stringify(res.outputs, null, 2));
      if (res.tool_proposals.length > 0) {
        setGeneratedProposals((prev) => [...res.tool_proposals, ...prev]);
      }
    } catch (err: unknown) {
      setSkillOutput(err instanceof Error ? err.message : "Skill execution failed.");
    }
  };

  const handleDiscoverMcp = async (e: React.FormEvent) => {
    e.preventDefault();
    setMcpError(null);
    setMcpTools([]);
    if (!mcpUrl.trim()) return;
    try {
      const res = await discoverMcpTools(mcpUrl.trim());
      setMcpTools(res.tools);
    } catch (err: unknown) {
      setMcpError(err instanceof Error ? err.message : "MCP discovery failed.");
    }
  };

  const handleProposeMcp = async (toolName: string) => {
    try {
      const prop = await proposeMcpTool(mcpServerName.trim() || "external_mcp", toolName, {});
      setGeneratedProposals((prev) => [prop, ...prev]);
    } catch (err: unknown) {
      setMcpError(err instanceof Error ? err.message : "Failed to propose MCP tool.");
    }
  };

  return (
    <div className="space-y-6">
      {/* Pending Proposals from Automations / Skills / MCP */}
      {generatedProposals.length > 0 && (
        <div className="hud-panel rounded-2xl p-5 space-y-3">
          <div className="flex items-center justify-between">
            <h2 className="text-sm font-semibold text-white flex items-center gap-2">
              <ShieldCheck className="w-4 h-4 hud-accent-text" />
              Pending Confirmation Proposals ({generatedProposals.length})
            </h2>
            <button
              type="button"
              onClick={() => setGeneratedProposals([])}
              className="text-xs text-slate-400 hover:text-white cursor-pointer"
            >
              Clear list
            </button>
          </div>
          <div className="space-y-2">
            {generatedProposals.map((prop) => {
              const st = proposalStates[prop.request_id]?.state ?? "pending";
              const note = proposalStates[prop.request_id]?.note;
              return (
                <div
                  key={prop.request_id}
                  className="p-3 rounded-xl bg-white/[0.04] border border-white/10 text-xs space-y-2"
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-hud-mono uppercase hud-accent-text">
                      {prop.tool_name} • {prop.risk_level}
                    </span>
                    <span className="text-[11px] text-slate-400 font-hud-mono">
                      {st.toUpperCase()}
                    </span>
                  </div>
                  <p className="text-slate-200">{prop.summary}</p>
                  {note && <p className={`text-[11px] ${st === "executed" ? "text-emerald-300" : "text-amber-200"}`}>{note}</p>}
                  {st === "pending" && (
                    <div className="flex gap-2">
                      <button
                        type="button"
                        onClick={() => onConfirmProposal(prop)}
                        className="inline-flex items-center gap-1 px-3 py-1 rounded-lg bg-emerald-500/20 border border-emerald-400/40 text-emerald-200 hover:bg-emerald-500/30 cursor-pointer"
                      >
                        <CheckCircle2 className="w-3.5 h-3.5" />
                        Confirm &amp; Execute
                      </button>
                      <button
                        type="button"
                        onClick={() => onCancelProposal(prop)}
                        className="inline-flex items-center gap-1 px-3 py-1 rounded-lg bg-rose-500/15 border border-rose-400/35 text-rose-200 hover:bg-rose-500/25 cursor-pointer"
                      >
                        <XCircle className="w-3.5 h-3.5" />
                        Cancel
                      </button>
                    </div>
                  )}
                  {st === "cancel_unconfirmed" && (
                    <div className="flex flex-wrap gap-2">
                      <button type="button" onClick={() => onCancelProposal(prop)} className="min-h-11 px-3 rounded-lg border border-white/30 text-xs text-amber-100">Retry cancellation</button>
                      <button type="button" onClick={() => onCheckProposal(prop)} className="min-h-11 px-3 rounded-lg border border-white/30 text-xs text-amber-100">Check saved status</button>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        </div>
      )}

      <div className="grid grid-cols-1 xl:grid-cols-2 gap-6">
        {/* Phase 10 Scheduled Rules */}
        <div className="hud-panel rounded-2xl p-5 space-y-4">
          <div className="flex items-center justify-between gap-2">
            <h2 className="text-base font-semibold text-white flex items-center gap-2">
              <Clock className="w-4 h-4 hud-accent-text" />
              Scheduled Automations ({automations.length})
            </h2>
            <button
              type="button"
              onClick={handleRunDue}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl hud-accent-bg border hud-accent-border text-xs font-hud-mono hud-accent-text hover:text-white cursor-pointer"
            >
              <Play className="w-3.5 h-3.5" />
              Run Due Now
            </button>
          </div>

          {statusMsg && (
            <div className="text-xs px-3 py-2 rounded-xl bg-white/[0.05] border border-white/10 text-slate-200">
              {statusMsg}
            </div>
          )}

          <form onSubmit={handleCreateRule} className="space-y-2.5 text-xs">
            <div className="flex flex-wrap gap-2">
              <input
                type="text"
                value={name}
                onChange={(e) => setName(e.target.value)}
                placeholder="Rule name (e.g. Morning standup proposal)"
                className="flex-1 min-w-[180px] bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white"
              />
              <select
                value={triggerType}
                onChange={(e) =>
                  setTriggerType(e.target.value as AutomationRule["trigger_type"])
                }
                aria-label="Trigger type"
                className="bg-[#0b1222] border border-white/10 rounded-xl px-3 py-2 text-white"
              >
                <option value="interval">Interval</option>
                <option value="daily_time">Daily Time</option>
                <option value="once">One-Shot (+1m)</option>
              </select>
              {triggerType === "interval" && (
                <input
                  type="number"
                  min={10}
                  value={intervalSec}
                  onChange={(e) => setIntervalSec(e.target.value)}
                  aria-label="Interval seconds"
                  className="w-24 bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white font-hud-mono"
                />
              )}
              {triggerType === "daily_time" && (
                <input
                  type="time"
                  value={dailyTime}
                  onChange={(e) => setDailyTime(e.target.value)}
                  aria-label="Daily time"
                  className="bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white font-hud-mono"
                />
              )}
            </div>
            <div className="flex flex-wrap gap-2">
              <select
                value={actionType}
                onChange={(e) =>
                  setActionType(e.target.value as AutomationRule["action_type"])
                }
                aria-label="Action type"
                className="bg-[#0b1222] border border-white/10 rounded-xl px-3 py-2 text-white"
              >
                <option value="daily_briefing">Daily Briefing (Read-Only)</option>
                <option value="propose_tool">Propose Task (Confirmed)</option>
                <option value="skill">Run TOML Skill</option>
              </select>
              {actionType === "propose_tool" && (
                <input
                  type="text"
                  value={proposalTitle}
                  onChange={(e) => setProposalTitle(e.target.value)}
                  placeholder="Proposed task title"
                  className="flex-1 min-w-[160px] bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white"
                />
              )}
              <button
                type="submit"
                className="inline-flex items-center gap-1 px-4 py-2 rounded-xl hud-accent-bg border hud-accent-border text-white font-semibold cursor-pointer"
              >
                <Plus className="w-3.5 h-3.5" />
                Add Rule
              </button>
            </div>
          </form>

          <div className="space-y-2 max-h-72 overflow-y-auto pr-1">
            {automations.length === 0 ? (
              <p className="text-xs text-slate-400">No automation rules stored yet.</p>
            ) : (
              automations.map((rule) => (
                <div
                  key={rule.id}
                  className="p-3 rounded-xl bg-white/[0.03] border border-white/10 text-xs flex items-center justify-between gap-2"
                >
                  <div className="min-w-0">
                    <div className="font-semibold text-white truncate">{rule.name}</div>
                    <div className="font-hud-mono text-[11px] text-slate-400">
                      {rule.trigger_type} • {rule.action_type} • runs={rule.run_count} •{" "}
                      <span className="hud-accent-text">{rule.status}</span>
                    </div>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    {rule.status === "active" ? (
                      <button
                        type="button"
                        onClick={async () => {
                          await pauseAutomation(rule.id);
                          await onRefresh();
                        }}
                        title="Pause rule"
                        className="p-1.5 rounded-lg text-slate-400 hover:text-white hover:bg-white/5 cursor-pointer"
                      >
                        <Pause className="w-3.5 h-3.5" />
                      </button>
                    ) : (
                      <button
                        type="button"
                        onClick={async () => {
                          await resumeAutomation(rule.id);
                          await onRefresh();
                        }}
                        title="Resume rule"
                        className="p-1.5 rounded-lg text-slate-400 hover:text-emerald-300 hover:bg-white/5 cursor-pointer"
                      >
                        <Play className="w-3.5 h-3.5" />
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={async () => {
                        await deleteAutomation(rule.id);
                        await onRefresh();
                      }}
                      title="Delete rule"
                      className="p-1.5 rounded-lg text-slate-400 hover:text-rose-400 hover:bg-white/5 cursor-pointer"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>

        {/* TOML Skill Runner & SSRF-Guarded MCP Discovery */}
        <div className="space-y-6">
          <div className="hud-panel rounded-2xl p-5 space-y-3">
            <h2 className="text-base font-semibold text-white flex items-center gap-2">
              <Terminal className="w-4 h-4 hud-accent-text" />
              TOML Skill Manifest Runner
            </h2>
            <div className="flex gap-2 text-xs">
              <input
                type="text"
                value={skillTopic}
                onChange={(e) => setSkillTopic(e.target.value)}
                placeholder="topic variable"
                className="flex-1 bg-white/[0.04] border border-white/10 rounded-xl px-3 py-1.5 text-white"
              />
              <button
                type="button"
                onClick={handleRunSkill}
                className="px-3.5 py-1.5 rounded-xl hud-accent-bg border hud-accent-border text-white font-semibold cursor-pointer"
              >
                Run Skill
              </button>
            </div>
            <textarea
              value={skillToml}
              onChange={(e) => setSkillToml(e.target.value)}
              rows={7}
              aria-label="Skill TOML manifest"
              className="w-full rounded-xl bg-[#050912] border border-white/10 p-3 text-[11px] font-hud-mono text-slate-200"
            />
            {skillOutput && (
              <pre className="p-3 rounded-xl bg-[#050912] border border-white/10 text-[11px] font-hud-mono text-emerald-300 overflow-x-auto max-h-40">
                {skillOutput}
              </pre>
            )}
          </div>

          <div className="hud-panel rounded-2xl p-5 space-y-3">
            <h2 className="text-base font-semibold text-white flex items-center gap-2">
              <Globe className="w-4 h-4 hud-accent-text" />
              SSRF-Guarded MCP Discovery
            </h2>
            <form onSubmit={handleDiscoverMcp} className="flex flex-wrap gap-2 text-xs">
              <input
                type="text"
                value={mcpServerName}
                onChange={(e) => setMcpServerName(e.target.value)}
                placeholder="Server alias"
                className="w-32 bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white"
              />
              <input
                type="url"
                value={mcpUrl}
                onChange={(e) => setMcpUrl(e.target.value)}
                placeholder="https://mcp.example.com/rpc"
                className="flex-1 min-w-[180px] bg-white/[0.04] border border-white/10 rounded-xl px-3 py-2 text-white"
              />
              <button
                type="submit"
                className="px-3.5 py-2 rounded-xl hud-accent-bg border hud-accent-border text-white font-semibold cursor-pointer"
              >
                Discover
              </button>
            </form>
            {mcpError && (
              <p className="text-xs text-rose-300 bg-rose-500/10 border border-rose-400/30 rounded-xl px-3 py-2">
                {mcpError}
              </p>
            )}
            {mcpTools.length > 0 && (
              <div className="space-y-2">
                {mcpTools.map((tool) => (
                  <div
                    key={tool.name}
                    className="p-2.5 rounded-xl bg-white/[0.03] border border-white/10 text-xs flex items-center justify-between gap-2"
                  >
                    <div>
                      <div className="font-hud-mono text-white">{tool.name}</div>
                      <div className="text-slate-400 text-[11px]">{tool.description}</div>
                    </div>
                    <button
                      type="button"
                      onClick={() => handleProposeMcp(tool.name)}
                      className="px-2.5 py-1 rounded-lg hud-accent-bg border hud-accent-border text-[11px] text-white cursor-pointer shrink-0"
                    >
                      Propose Call
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
