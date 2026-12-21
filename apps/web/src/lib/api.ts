/**
 * 🟣 NIMMY — Client API Service
 * ==============================
 * Connects Next.js Web Control Center directly to Python AI Brain (port 8000/8001)
 * with controlled tool proposals, confirmation execution, and explicit errors.
 * The device header is metadata, not production authentication. An owner-session
 * sign-in/token-refresh flow is still required for authenticated deployments.
 */

export interface ChatMessage {
  role: "user" | "assistant" | "system" | "tool";
  content: string;
  timestamp?: string;
  messageId?: string;
  intent?: string;
  toolProposals?: ToolProposal[];
  actionResult?: string;
  clarification?: string;
}

export interface ToolCall {
  name: string;
  arguments: Record<string, unknown>;
}

export interface ToolProposal {
  request_id: string;
  tool_name: string;
  intent: string;
  arguments: Record<string, unknown>;
  risk_level: "read_only" | "persistent" | "external" | "destructive" | "financial";
  requires_confirmation: boolean;
  summary: string;
  clarification_needed?: string;
  arguments_hash?: string | null;
  expires_at?: string | null;
  execution_supported?: boolean;
}

export interface ToolExecuteResponse {
  success: boolean;
  message: string;
  tool_name: string;
  request_id: string;
  record_id?: string;
  was_duplicate: boolean;
  audit_id?: string;
  warning?: string;
  data?: Record<string, unknown>;
}

export interface BrainHealthStatus {
  online: boolean;
  source: "gateway" | "ai_brain" | "offline";
  service: string;
}

export interface ChatResponse {
  reply: string;
  role: string;
  intent: string;
  tool_calls: ToolCall[];
  tool_proposals?: ToolProposal[];
  knowledge_route?: string;
  requires_confirmation?: boolean;
  clarification?: string;
  metadata?: Record<string, unknown>;
  session_id: string;
  timestamp: string;
  offline?: boolean;
  transport_mode?: "live_gateway" | "live_ai_brain" | "local_offline" | "request_failed";
  error?: { code: string; status?: number };
}

export interface MemoryNode {
  id: string;
  category: string;
  content: string;
  confidence: number;
  confidence_tier?: string;
  source_type?: string;
  source_name?: string;
  user_confirmed?: boolean;
  status?: string;
  previous_value?: string;
  tags?: string[];
  created_at?: string;
  updated_at?: string;
  updatedAt?: string;
}

export interface TaskItem {
  id: string;
  title: string;
  description?: string;
  priority: "urgent" | "high" | "medium" | "low";
  status: "todo" | "in_progress" | "done" | "cancelled";
  due_date?: string;
  completed_at?: string;
  tags?: string[];
  created_at?: string;
}

export interface ReminderItem {
  id: string;
  title: string;
  scheduled_at: string;
  timezone: string;
  status: string;
  notes?: string;
}

export interface CalendarEventItem {
  id: string;
  title: string;
  event_type: string;
  start_time: string;
  end_time?: string;
  location?: string;
}

export interface NoteItem {
  id: string;
  title: string;
  content: string;
  created_at: string;
}

export interface AuditLogItem {
  id: string;
  request_id: string;
  action_type: string;
  tool_name: string;
  source: string;
  status: string;
  metadata?: Record<string, unknown>;
  error_code?: string;
  created_at: string;
  executed_at?: string;
}

export interface FeedbackSubmission {
  session_id: string;
  message_id?: string;
  is_positive: boolean;
  error_category?:
    | "wrong_information"
    | "wrong_action"
    | "wrong_interpretation"
    | "wrong_memory"
    | "other";
  feedback_text?: string;
  suggested_correction?: string;
}

export interface TimelineEvent {
  time: string;
  source: string;
  title: string;
  detail?: string;
  status?: string;
}

export interface WhatHappenedResponse {
  date: string;
  summary: string;
  events: TimelineEvent[];
  total_events: number;
}

export interface ExtractedCandidate {
  category: string;
  content: string;
  confidence: number;
  suggested_action: string;
  requires_user_confirmation: boolean;
}

export interface RecordingExtractResponse {
  recording_id?: string;
  retention_status: string;
  expires_at?: string;
  summary: string;
  candidates: ExtractedCandidate[];
}

export interface TaskParseResult {
  title: string;
  priority: "urgent" | "high" | "medium" | "low";
  due_date?: string;
  estimated_minutes?: number;
  tags: string[];
  suggested_action: string;
}

export interface SummarizeResult {
  summary: string;
  key_points: string[];
  word_count: number;
}

export interface PlanDayResult {
  date: string;
  blocks: Array<{ time: string; type: string; title: string; priority: string }>;
  summary: string;
  total_items: number;
}

export interface LanguageTutorResult {
  language: string;
  phrase_native: string;
  phrase_phonetic: string;
  translation: string;
  grammar_note: string;
  practice_tip: string;
  example_conversation: Array<{ speaker: string; line: string; meaning: string }>;
}

export interface TraceStats {
  total_traces: number;
  avg_latency_ms: number;
  total_tokens: number;
  by_provider: Array<{
    provider: string;
    count: number;
    avg_latency_ms: number;
  }>;
}

export interface TraceRecord {
  id: string;
  session_id: string;
  query: string;
  intent: string;
  provider: string;
  model: string;
  complexity_tier: string;
  complexity_score: number;
  latency_ms: number;
  total_tokens: number;
  proposal_count: number;
  reply_preview: string;
  outcome: string;
  created_at: string;
}

export interface AutomationRule {
  id: string;
  name: string;
  description: string;
  trigger_type: "interval" | "once" | "daily_time";
  trigger_config: Record<string, unknown>;
  action_type: "daily_briefing" | "propose_tool" | "skill";
  action_config: Record<string, unknown>;
  status: "active" | "paused" | "disabled" | "error";
  next_run_at?: string | null;
  last_run_at?: string | null;
  run_count: number;
  created_at: string;
}

export interface AutomationRun {
  id: string;
  automation_id: string;
  status: string;
  proposals: ToolProposal[];
  output: Record<string, unknown>;
  error_message?: string | null;
  ran_at: string;
}

export interface McpToolDescriptor {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
}

export interface BrainTelemetry {
  service: string;
  status: string;
  user_scope?: string;
  auth_mode?: string;
  memory_nodes_count?: number;
  pending_tasks_count?: number;
  pending_reminders_count?: number;
  gemini_api_configured?: boolean;
  ollama_configured?: boolean;
  openai_compat_configured?: boolean;
  llm_provider_mode?: string;
  trace_stats?: TraceStats;
  supabase_configured?: boolean;
  model_in_use?: string;
  error_message?: string;
}

export interface VoiceStatusInfo {
  configured: boolean;
  agent_name: string;
  local_identity_allowed: boolean;
  token_ttl_seconds: number;
}

const AI_BRAIN_BASE_URL =
  process.env.NEXT_PUBLIC_AI_BRAIN_URL || "/api/brain";

function getDeviceId(): string {
  if (typeof window === "undefined") return "web_ssr_client";
  const key = "nimmy_web_device_id";
  let id = window.localStorage.getItem(key);
  if (!id || !/^[A-Za-z0-9_-]{8,64}$/.test(id)) {
    id = `web_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 8)}`;
    window.localStorage.setItem(key, id);
  }
  return id;
}

function defaultHeaders(): Record<string, string> {
  return {
    "Content-Type": "application/json",
    "X-Nimmy-Device-Id": getDeviceId(),
  };
}

export class ApiRequestError extends Error {
  readonly code: string;
  readonly status?: number;

  constructor(code: string, message: string, status?: number) {
    super(message);
    this.name = "ApiRequestError";
    this.code = code;
    this.status = status;
  }
}

function responseError(status: number): ApiRequestError {
  if (status === 401) {
    return new ApiRequestError(
      "authentication_required",
      "This service requires an authenticated owner session. Web sign-in is not connected in this build.",
      status
    );
  }
  if (status === 403) return new ApiRequestError("access_denied", "This identity is not allowed to use this Nimmy service.", status);
  if (status === 404) return new ApiRequestError("feature_unavailable", "This feature is not available on the configured backend.", status);
  if (status === 409) return new ApiRequestError("action_conflict", "This action changed or already finished. Check its saved status before retrying.", status);
  if (status === 429) return new ApiRequestError("rate_limited", "Too many requests. Wait a moment and try again.", status);
  if (status >= 500) return new ApiRequestError("service_unavailable", "The Nimmy service is temporarily unavailable. Try again later.", status);
  return new ApiRequestError("request_rejected", "The request was not accepted. Review your input and try again.", status);
}

export function apiErrorMessage(error: unknown, fallback = "The request could not be completed. Try again."): string {
  return error instanceof ApiRequestError ? error.message : fallback;
}

export function brainStatusLabel(status?: string): string {
  if (status === "operational") return "ONLINE";
  if (status === "authentication_required") return "SIGN IN REQUIRED";
  if (status === "access_denied") return "ACCESS DENIED";
  if (status === "rate_limited") return "RATE LIMITED";
  if (status === "request_timeout") return "TIMED OUT";
  if (status === "offline" || status === "network_unreachable") return "OFFLINE";
  return status ? "UNAVAILABLE" : "CHECKING";
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isOptionalText(value: unknown): boolean {
  return value == null || typeof value === "string";
}

function isToolProposal(value: unknown): value is ToolProposal {
  return isRecord(value) &&
    typeof value.request_id === "string" && Boolean(value.request_id.trim()) &&
    typeof value.tool_name === "string" && Boolean(value.tool_name.trim()) &&
    typeof value.intent === "string" && isRecord(value.arguments) &&
    ["read_only", "persistent", "external", "destructive", "financial"].includes(String(value.risk_level)) &&
    typeof value.requires_confirmation === "boolean" && typeof value.summary === "string" &&
    isOptionalText(value.clarification_needed) && isOptionalText(value.expires_at) &&
    (value.arguments_hash == null || (typeof value.arguments_hash === "string" && /^[0-9a-f]{64}$/.test(value.arguments_hash))) &&
    (value.execution_supported === undefined || typeof value.execution_supported === "boolean");
}

function isChatResponse(value: unknown, sessionId: string): value is ChatResponse {
  return isRecord(value) && value.role === "assistant" &&
    typeof value.reply === "string" && Boolean(value.reply.trim()) &&
    typeof value.intent === "string" && value.session_id === sessionId &&
    typeof value.timestamp === "string" && Number.isFinite(Date.parse(value.timestamp)) &&
    Array.isArray(value.tool_calls) && value.tool_calls.every((call) =>
      isRecord(call) && typeof call.name === "string" && isRecord(call.arguments)) &&
    (value.tool_proposals === undefined || (Array.isArray(value.tool_proposals) && value.tool_proposals.every(isToolProposal))) &&
    (value.requires_confirmation === undefined || typeof value.requires_confirmation === "boolean") &&
    isOptionalText(value.clarification);
}

function isExecutionResponse(value: unknown, requestId: string, toolName: string): value is ToolExecuteResponse {
  return isRecord(value) && typeof value.success === "boolean" &&
    value.request_id === requestId && value.tool_name === toolName &&
    typeof value.message === "string" && Boolean(value.message.trim()) &&
    typeof value.was_duplicate === "boolean" && isOptionalText(value.record_id) &&
    isOptionalText(value.audit_id) && isOptionalText(value.warning) &&
    (value.data == null || isRecord(value.data));
}

async function requestJson<T>(
  path: string,
  init: RequestInit = {},
  timeoutMs: number = 10000
): Promise<T> {
  const headers = { ...defaultHeaders(), ...(init.headers || {}) };
  let res: Response;
  try {
    res = await fetch(`${AI_BRAIN_BASE_URL}${path}`, {
      ...init,
      headers,
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error: unknown) {
    if (error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError")) {
      throw new ApiRequestError("request_timeout", "The request timed out. Its result is unconfirmed; check saved status before retrying.");
    }
    throw new ApiRequestError("network_unreachable", "The Nimmy service could not be reached. Check your connection and try again.");
  }
  if (!res.ok) {
    throw responseError(res.status);
  }
  try {
    return (await res.json()) as T;
  } catch {
    throw new ApiRequestError("invalid_response", "The service returned an unreadable result. Check saved status before retrying.");
  }
}

export async function checkBrainHealth(): Promise<BrainHealthStatus> {
  try {
    await requestJson<{ status: string }>("/health", {}, 2500);
    return {
      online: true,
      source: "ai_brain",
      service: "nimmy-ai-brain",
    };
  } catch {
    return {
      online: false,
      source: "offline",
      service: "offline-preview",
    };
  }
}

export async function sendChatMessage(
  messages: ChatMessage[],
  sessionId: string = "web-session",
  context?: Record<string, unknown>
): Promise<ChatResponse> {
  try {
    const res = await requestJson<unknown>(
      "/api/v1/chat",
      {
        method: "POST",
        body: JSON.stringify({
          messages: messages.map((m) => ({ role: m.role, content: m.content })),
          session_id: sessionId,
          timezone:
            typeof Intl !== "undefined"
              ? Intl.DateTimeFormat().resolvedOptions().timeZone
              : "Asia/Kolkata",
          source: "text",
          ...(context ? { context } : {}),
        }),
      },
      15000
    );
    if (!isChatResponse(res, sessionId)) {
      throw new ApiRequestError("invalid_response", "The service returned an invalid chat response. Try again.");
    }
    return {
      ...res,
      transport_mode: "live_ai_brain",
    };
  } catch (error: unknown) {
    const failure = error instanceof ApiRequestError
      ? error
      : new ApiRequestError("request_failed", "The request could not be completed. Try again.");
    return {
      reply: failure.message,
      role: "assistant",
      intent: failure.code,
      tool_calls: [],
      tool_proposals: [],
      requires_confirmation: false,
      session_id: sessionId,
      timestamp: new Date().toISOString(),
      offline: failure.code === "network_unreachable",
      transport_mode: "request_failed",
      error: { code: failure.code, status: failure.status },
    };
  }
}

type BoundApproval = { token: string; hash: string; fingerprint: string };
// Memory-only recovery for an uncertain transport result; never persist credentials.
const toolApprovals = new Map<string, BoundApproval>();

function stableJson(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(",")}]`;
  if (value !== null && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return `{${Object.keys(record).sort().map((key) => `${JSON.stringify(key)}:${stableJson(record[key])}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}

export async function executeToolProposal(params: {
  request_id: string;
  tool_name: string;
  arguments: Record<string, unknown>;
  arguments_hash?: string | null;
  confirmed: boolean;
  source?: string;
  original_text?: string;
}): Promise<ToolExecuteResponse> {
  const fail = (message: string): ToolExecuteResponse => ({
    success: false, message, tool_name: params.tool_name,
    request_id: params.request_id, was_duplicate: false,
  });
  if (!params.confirmed) return fail("Explicit review is required before execution.");
  if (!params.arguments_hash || !/^[0-9a-f]{64}$/.test(params.arguments_hash)) {
    return fail("This card lacks the current approval contract. Request a new proposal and review it again.");
  }
  const cacheKey = `${getDeviceId()}:${params.request_id}`;
  const fingerprint = stableJson({ tool_name: params.tool_name, arguments: params.arguments });
  try {
    let approval = toolApprovals.get(cacheKey);
    if (approval && (approval.hash !== params.arguments_hash || approval.fingerprint !== fingerprint)) {
      return fail("The action changed after review. Request a new proposal before continuing.");
    }
    if (!approval) {
      const response = await requestJson<unknown>(
        `/api/v1/tools/proposals/${encodeURIComponent(params.request_id)}/approve`,
        { method: "POST", body: JSON.stringify({ arguments_hash: params.arguments_hash }) }
      );
      if (!isRecord(response) || response.request_id !== params.request_id ||
          typeof response.approval_token !== "string" || !response.approval_token.trim() || response.approval_token.length > 256 ||
          typeof response.expires_at !== "string" || !Number.isFinite(Date.parse(response.expires_at))) {
        return fail("Approval could not be verified. Review the action again.");
      }
      approval = { token: response.approval_token, hash: params.arguments_hash, fingerprint };
      if (toolApprovals.size >= 128) toolApprovals.delete(toolApprovals.keys().next().value!);
      toolApprovals.set(cacheKey, approval);
    }
    const result = await requestJson<unknown>("/api/v1/tools/execute", {
      method: "POST",
      body: JSON.stringify({
        request_id: params.request_id, tool_name: params.tool_name,
        arguments: params.arguments, confirmed: true, source: params.source ?? "text",
        ...(params.original_text ? { original_text: params.original_text } : {}),
        approval_token: approval.token,
      }),
    });
    if (!isExecutionResponse(result, params.request_id, params.tool_name)) {
      return fail("The action outcome is unconfirmed because the service response did not match this reviewed action. Check its saved status before retrying.");
    }
    return result;
  } catch (err: unknown) {
    // Keep the original bound nonce after uncertainty; do not silently mint a
    // new approval. The server validates expiry/state and returns cached outcomes.
    return fail(err instanceof Error ? err.message : "The action outcome is unconfirmed. Check its saved status before retrying.");
  }
}

export async function cancelToolProposal(
  paramsOrRequestId:
    | {
        request_id: string;
        tool_name: string;
        reason?: string;
      }
    | string,
  toolName?: string,
  reason?: string
): Promise<{ synced: boolean; message: string }> {
  const payload =
    typeof paramsOrRequestId === "string"
      ? {
          request_id: paramsOrRequestId,
          tool_name: toolName || "unknown",
          ...(reason ? { reason } : {}),
        }
      : paramsOrRequestId;

  try {
    const result = await requestJson<{ status?: string; request_id?: string }>("/api/v1/tools/cancel", {
      method: "POST",
      body: JSON.stringify(payload),
    });
    if (result.status !== "cancelled" || result.request_id !== payload.request_id) {
      return { synced: false, message: "Cancellation was not confirmed. Check the action's saved status before retrying." };
    }
    toolApprovals.delete(`${getDeviceId()}:${payload.request_id}`);
    return { synced: true, message: "Cancellation confirmed by the server." };
  } catch (error: unknown) {
    return { synced: false, message: `Cancellation is unconfirmed. ${apiErrorMessage(error, "Check the action's saved status before retrying.")}` };
  }
}

export interface ToolProposalOutcome {
  state: "pending" | "executed" | "failed" | "cancelled" | "unconfirmed";
  message: string;
  result?: ToolExecuteResponse;
}

// Read the original owner-bound review without approving or executing anything.
export async function checkToolProposalOutcome(proposal: ToolProposal): Promise<ToolProposalOutcome> {
  const unconfirmed = (message: string): ToolProposalOutcome => ({ state: "unconfirmed", message });
  if (!proposal.arguments_hash || !/^[0-9a-f]{64}$/.test(proposal.arguments_hash)) {
    return unconfirmed("This review cannot be verified. Check your saved data before starting another action.");
  }
  try {
    const status = await requestJson<unknown>(`/api/v1/tools/proposals/${encodeURIComponent(proposal.request_id)}`);
    if (!isRecord(status) || status.request_id !== proposal.request_id || status.tool_name !== proposal.tool_name ||
        status.arguments_hash !== proposal.arguments_hash || !isRecord(status.arguments) ||
        stableJson(status.arguments) !== stableJson(proposal.arguments)) {
      return unconfirmed("The saved status did not match this exact review. Its outcome remains unconfirmed.");
    }
    if (status.state === "canceled") {
      toolApprovals.delete(`${getDeviceId()}:${proposal.request_id}`);
      return { state: "cancelled", message: "The server confirms this review was cancelled." };
    }
    if (status.state === "executed" || status.state === "failed") {
      if (!isExecutionResponse(status.result, proposal.request_id, proposal.tool_name) ||
          status.result.success !== (status.state === "executed")) {
        return unconfirmed("The saved action result could not be verified. Check your saved data before retrying.");
      }
      return { state: status.state, message: status.result.message, result: status.result };
    }
    if (status.state === "pending" || status.state === "approved") {
      return { state: "pending", message: "The server still has this review pending. You can retry cancellation or check again." };
    }
    return unconfirmed("The service has no verified server execution result for this review. Check your saved data.");
  } catch (error: unknown) {
    return unconfirmed(`The action outcome is unconfirmed. ${apiErrorMessage(error)}`);
  }
}

export async function prepareToolProposal(
  toolName: string,
  args: Record<string, unknown>
): Promise<ToolProposal> {
  const proposal = await requestJson<unknown>("/api/v1/tools/proposals", {
    method: "POST",
    body: JSON.stringify({ tool_name: toolName, arguments: args, source: "manual" }),
  });
  if (!isToolProposal(proposal) || proposal.tool_name !== toolName) {
    throw new ApiRequestError("invalid_proposal", "The service returned an invalid action review. Your draft has not been submitted for execution.");
  }
  return proposal;
}

export async function fetchTasks(status?: string): Promise<TaskItem[]> {
  const qs = status ? `?status=${encodeURIComponent(status)}` : "";
  return requestJson<TaskItem[]>(`/api/v1/tasks${qs}`);
}

export async function createTask(payload: {
  title: string;
  priority?: TaskItem["priority"];
  description?: string;
  due_date?: string;
}): Promise<TaskItem> {
  return requestJson<TaskItem>("/api/v1/tasks", {
    method: "POST",
    body: JSON.stringify(payload),
  });
}

export async function updateTask(
  taskId: string,
  patch: Partial<Pick<TaskItem, "title" | "priority" | "status" | "due_date" | "description">>
): Promise<TaskItem> {
  return requestJson<TaskItem>(`/api/v1/tasks/${encodeURIComponent(taskId)}`, {
    method: "PATCH",
    body: JSON.stringify(patch),
  });
}

export async function deleteTask(taskId: string): Promise<void> {
  await requestJson(`/api/v1/tasks/${encodeURIComponent(taskId)}`, {
    method: "DELETE",
  });
}

export async function fetchAgenda(): Promise<{
  reminders: ReminderItem[];
  calendar_events: CalendarEventItem[];
  notes: NoteItem[];
}> {
  return requestJson("/api/v1/tools/agenda");
}

export async function fetchAuditLogs(limit: number = 50): Promise<AuditLogItem[]> {
  return requestJson<AuditLogItem[]>(`/api/v1/tools/audit?limit=${limit}`);
}

export async function fetchMemories(
  query?: string,
  category?: string
): Promise<MemoryNode[]> {
  const params = new URLSearchParams();
  if (query) params.set("query", query);
  if (category) params.set("category", category);
  const qs = params.toString() ? `?${params.toString()}` : "";
  return requestJson<MemoryNode[]>(`/api/v1/memory${qs}`);
}

export async function createMemory(payload: {
  category: string;
  content: string;
  tags?: string[];
}): Promise<MemoryNode> {
  return requestJson<MemoryNode>("/api/v1/memory", {
    method: "POST",
    body: JSON.stringify({
      ...payload,
      source_type: "user_explicit",
      user_confirmed: true,
    }),
  });
}

export async function deleteMemory(memoryId: string): Promise<void> {
  await requestJson(`/api/v1/memory/${encodeURIComponent(memoryId)}`, {
    method: "DELETE",
  });
}

export async function submitFeedback(
  feedback: FeedbackSubmission
): Promise<boolean> {
  try {
    await requestJson("/api/v1/intelligence/feedback", {
      method: "POST",
      body: JSON.stringify(feedback),
    });
    return true;
  } catch {
    return false;
  }
}

export async function submitCorrection(
  originalData: string,
  correctedData: string,
  context?: string
): Promise<{ response: string; pattern_learned: boolean }> {
  return requestJson("/api/v1/intelligence/correct", {
    method: "POST",
    body: JSON.stringify({
      original_data: originalData,
      corrected_data: correctedData,
      context,
    }),
  });
}

export async function fetchTimeline(
  targetDate: string = "today"
): Promise<WhatHappenedResponse> {
  return requestJson<WhatHappenedResponse>("/api/v1/intelligence/what-happened", {
    method: "POST",
    body: JSON.stringify({ target_date: targetDate }),
  });
}

export async function extractRecordingCandidates(
  transcript: string,
  title?: string
): Promise<RecordingExtractResponse> {
  return requestJson<RecordingExtractResponse>(
    "/api/v1/intelligence/recording/extract-candidates",
    {
      method: "POST",
      body: JSON.stringify({ transcript, title, retention_status: "temporary" }),
    }
  );
}

export async function parseTaskIntent(text: string): Promise<TaskParseResult> {
  return requestJson<TaskParseResult>("/api/v1/tasks/parse", {
    method: "POST",
    body: JSON.stringify({ text }),
  });
}

export async function summarizeText(
  text: string,
  maxLength: number = 250
): Promise<SummarizeResult> {
  return requestJson<SummarizeResult>("/api/v1/summarize", {
    method: "POST",
    body: JSON.stringify({ text, max_length: maxLength }),
  });
}

export async function planDay(): Promise<PlanDayResult> {
  return requestJson<PlanDayResult>("/api/v1/skills/plan-day", {
    method: "POST",
    body: JSON.stringify({}),
  });
}

export async function languageTutor(
  targetLanguage: string,
  topicOrPhrase: string,
  proficiency: string = "beginner"
): Promise<LanguageTutorResult> {
  return requestJson<LanguageTutorResult>("/api/v1/skills/language-tutor", {
    method: "POST",
    body: JSON.stringify({
      target_language: targetLanguage,
      topic_or_phrase: topicOrPhrase,
      user_proficiency: proficiency,
    }),
  });
}

export async function fetchVoiceStatus(): Promise<VoiceStatusInfo | null> {
  try {
    return await requestJson<VoiceStatusInfo>("/api/v1/voice/status", {}, 2500);
  } catch {
    return null;
  }
}

export async function fetchBrainTelemetry(): Promise<BrainTelemetry> {
  try {
    return await requestJson<BrainTelemetry>("/telemetry", {}, 2500);
  } catch (error: unknown) {
    return {
      service: "nimmy-ai-brain",
      status: error instanceof ApiRequestError ? error.code : "request_failed",
      error_message: apiErrorMessage(error),
    };
  }
}

export async function fetchTraces(
  query: string = "",
  limit: number = 30
): Promise<{ traces: TraceRecord[]; count: number }> {
  const params = new URLSearchParams();
  if (query.trim()) params.set("q", query.trim());
  params.set("limit", String(limit));
  return requestJson(`/api/v1/intelligence/traces?${params.toString()}`);
}

export async function fetchAutomations(): Promise<AutomationRule[]> {
  return requestJson<AutomationRule[]>("/api/v1/automations");
}

export async function createAutomation(payload: {
  name: string;
  description?: string;
  trigger_type: AutomationRule["trigger_type"];
  trigger_config: Record<string, unknown>;
  action_type: AutomationRule["action_type"];
  action_config: Record<string, unknown>;
}): Promise<AutomationRule> {
  return requestJson<AutomationRule>("/api/v1/automations", {
    method: "POST",
    body: JSON.stringify(payload),
  });
}

export async function pauseAutomation(ruleId: string): Promise<AutomationRule> {
  return requestJson<AutomationRule>(
    `/api/v1/automations/${encodeURIComponent(ruleId)}/pause`,
    { method: "POST" }
  );
}

export async function resumeAutomation(ruleId: string): Promise<AutomationRule> {
  return requestJson<AutomationRule>(
    `/api/v1/automations/${encodeURIComponent(ruleId)}/resume`,
    { method: "POST" }
  );
}

export async function deleteAutomation(ruleId: string): Promise<void> {
  await requestJson(`/api/v1/automations/${encodeURIComponent(ruleId)}`, {
    method: "DELETE",
  });
}

export async function runDueAutomations(): Promise<{
  executed_count: number;
  runs: AutomationRun[];
}> {
  return requestJson("/api/v1/automations/run-due", {
    method: "POST",
    body: JSON.stringify({}),
  });
}

export async function previewSkillToml(
  toml: string,
  variables: Record<string, unknown> = {}
): Promise<{
  skill: string;
  outputs: Record<string, unknown>;
  tool_proposals: ToolProposal[];
  requires_confirmation: boolean;
}> {
  return requestJson("/api/v1/automations/skills/preview", {
    method: "POST",
    body: JSON.stringify({ toml, variables }),
  });
}

export async function discoverMcpTools(
  url: string,
  token?: string,
  allowPrivate: boolean = false
): Promise<{ tools: McpToolDescriptor[]; count: number }> {
  return requestJson("/api/v1/automations/mcp/discover", {
    method: "POST",
    body: JSON.stringify({
      url,
      ...(token ? { token } : {}),
      allow_private: allowPrivate,
    }),
  });
}

export async function proposeMcpTool(
  serverName: string,
  toolName: string,
  args: Record<string, unknown> = {}
): Promise<ToolProposal> {
  return requestJson<ToolProposal>("/api/v1/automations/mcp/propose", {
    method: "POST",
    body: JSON.stringify({
      server_name: serverName,
      tool_name: toolName,
      arguments: args,
    }),
  });
}
