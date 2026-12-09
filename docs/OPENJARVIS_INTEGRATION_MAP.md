# OpenJarvis → Nimmy Architecture Mapping & Integration Plan

> **Source Reference:** `/data/user/0/ai.antigem/files/home/OpenJarvis` (`70643a08`, `main`)
> **Target Service:** `/data/user/0/ai.antigem/files/home/Nimmy/services/ai-brain`
> **Policy Compliance:** Follows `AGENTS.md` §7 (Scope-Creep Guard), §9–§11 (Controlled Tool System & Confirmation), §16 (Security & Privacy), and §20 (Inspection & Implementation Order).

---

## 1. Architectural Compatibility & Key Constraints

| Dimension | OpenJarvis | Nimmy (`services/ai-brain`) | Integration Rule for Nimmy |
|---|---|---|---|
| **Tool Mutation Boundary** | Agents invoke `ToolExecutor` directly during loops (`agents/orchestrator.py`). | **Strict Proposal Gate:** AI models may only emit `ToolProposal` (`tool_engine.py`); state changes require explicit user confirmation via `/api/v1/tools/execute` (`ToolEngine.execute()`). | **Mandatory:** Any OpenJarvis engine, skill, MCP tool, or scheduled automation must emit a `ToolProposal` (or run only allow-listed `READ_ONLY` tools) and log to Nimmy's append-only `audit` table. |
| **User Isolation & Auth** | Single-user local config (`~/.openjarvis/`). | Multi-tenant user scoping via `resolve_auth_context()` (`auth_guard.py`: Supabase/JWT Bearer or isolated `local-<device_id>`). | **Mandatory:** All FTS5 memory indexes, traces, skills, MCP configs, and scheduled automations must be strictly partitioned by `user_id`. |
| **Native Rust Dependency** | `tools/storage/sqlite.py` and `bm25.py` require `openjarvis_rust` (`_rust_bridge.py`). | `AGENTS.md` §8 forbids introducing Rust/C++/Go without measured benchmark evidence; `.venv` runs pure Python 3.12 (`sqlite3` with `ENABLE_FTS5`). | **Adapt in Pure Python:** Port OpenJarvis algorithms (FTS5 + triggers, RRF fusion, chunking, token-bucket rate limiter, regex security scanners) in pure Python without adding `openjarvis_rust` or new pip dependencies. |
| **Offline / Local-First** | Local engines first (`OllamaEngine`, `_OpenAICompatibleEngine`), cloud optional. | Currently depends on `GEMINI_API_KEY` (empty in `.env`) + deterministic NLU fallback (`llm_engine.py`). | **Direct Upgrade:** Add a pluggable `InferenceEngine` layer supporting Ollama, OpenAI-compatible local/remote servers (llama.cpp, vLLM, LM Studio), and Gemini, with graceful fallback to deterministic NLU. |

---

## 2. Module-to-Phase Mapping

| # | OpenJarvis Source | Nimmy Target Phase & Docs | Nimmy Target Module(s) | Key Capabilities Adopted |
|---|---|---|---|---|
| **1** | `engine/_stubs.py`, `engine/_openai_compat.py`, `engine/ollama.py` | **Phase 5** (AI Brain + Tool System) | `app/services/inference/` (`base.py`, `ollama_engine.py`, `openai_compat_engine.py`, `gemini_engine.py`, `registry.py`) + `app/services/llm_engine.py` | Uniform `InferenceEngine` interface (`generate`, `list_models`, `health`), local-first engine discovery & health probing (`NIMMY_LLM_PROVIDER=auto\|ollama\|openai_compat\|gemini\|local_nlu`), OpenAI-format tool-call parsing mapped to Nimmy's `ToolProposal`. |
| **2** | `tools/storage/sqlite.py` (FTS5 schema), `tools/storage/hybrid.py`, `tools/storage/chunking.py`, `memory/store.py` | **Phase 7 & 9B** (Memory + Universal Search) | `app/services/storage_store.py`, `app/services/memory_vault.py`, `app/services/intelligence/chunking.py` | SQLite `FTS5` virtual table (`memories_fts` + insert/delete/update sync triggers for true deletion parity), `reciprocal_rank_fusion()` combining FTS5 BM25 rank + existing token/char-trigram score, trust/provenance gating, and `ChunkConfig`/`chunk_text()` for notes & transcripts. |
| **3** | `traces/store.py`, `traces/collector.py`, `learning/routing/complexity.py`, `learning/routing/router.py` | **Phase 5, 7 & 13** (AI Brain, Learning, Telemetry) | `app/services/traces/` (`store.py`, `collector.py`, `router.py`), `app/main.py` (`/telemetry`) | SQLite `traces` + `trace_steps` + `traces_fts` (strictly `user_id`-scoped), latency/token/outcome recording per turn, `score_complexity()` query analyzer for routing between fast local models, larger models, or deterministic NLU. |
| **4** | `security/scanner.py`, `security/injection_scanner.py`, `security/rate_limiter.py`, `security/ssrf.py` | **Phase 15** (Security + Privacy + Data Controls) | `app/services/security/` (`scanners.py`, `rate_limiter.py`, `ssrf.py`), middleware/dependencies in `app/main.py` & `app/services/llm_engine.py` | `SecretScanner` + `PIIScanner` (prevent leaking keys/tokens into traces, logs, or external LLMs), `InjectionScanner` (flag prompt/delimiter/shell injection attempts), thread-safe `RateLimiter` (`TokenBucket`) across `/api/v1/*`, and `is_private_ip` / URL SSRF validation for external connectors/MCP URLs. |
| **5** | `skills/loader.py`, `mcp/client.py`, `mcp/protocol.py`, `scheduler/scheduler.py` | **Phase 10** (Automation Engine) & **Phase 5** (Tool System) | `app/services/automation/` (`scheduler.py`, `skills_loader.py`, `mcp_adapter.py`), `app/routers/automations.py` | Persistent `automations` SQLite table aligned with `database/migrations/012_automations.sql` (`cron`/`interval`/`once`), TOML skill workflow manifests (`READ_ONLY` steps execute directly; state-changing steps emit `ToolProposal`s for user confirmation), and SSRF-checked HTTP MCP tool discovery gated by `ToolEngine`. |

---

## 3. Exact Implementation Order

Each slice will be implemented, unit/integration-tested in `services/ai-brain/tests`, and verified against existing tests (`26/26` baseline) with zero regressions:

1. **Slice 1 — Security Guardrails & Rate Limiting (Phase 15):**
   - Add `SecretScanner`, `PIIScanner`, `InjectionScanner`, `TokenBucket`/`RateLimiter`, and SSRF URL validator (`app/services/security/`).
   - Redact secrets/PII before LLM prompt dispatch and trace/audit logging; apply per-user/device rate limiting; add negative security tests.
2. **Slice 2 — Local-First Inference Engine Layer (Phase 5):**
   - Add `InferenceEngine` abstraction + `OllamaEngine`, `OpenAICompatibleEngine`, and `GeminiEngine` wrapper (`app/services/inference/`).
   - Wire into `LLMEngine` with automatic provider priority (`ollama` / `openai_compat` / `gemini` / deterministic `local_nlu`), preserving `ToolProposal` and `ConfirmationPolicy` invariants.
3. **Slice 3 — FTS5 + Hybrid RRF Memory & Chunking (Phase 7 / 9B):**
   - Add `memories_fts` (`FTS5` + `INSERT`/`UPDATE`/`DELETE` triggers) in `NimmyStore` so deletions purge inverted index entries cleanly.
   - Fuse FTS5 rank with `SemanticMemoryVault` token/char-trigram similarity via `reciprocal_rank_fusion()`, plus `chunk_text()` for long documents/transcripts.
4. **Slice 4 — Trace Store & Complexity-Aware Router (Phase 5 / 7 / 13):**
   - Add user-scoped `traces` / `trace_steps` persistence + `TraceCollector` + `score_complexity()` router in `app/services/traces/`.
   - Expose per-user trace metrics safely in `/telemetry` and `/api/v1/intelligence/traces` (secrets redacted).
5. **Slice 5 — Automation Scheduler, Skill Manifests & Gated MCP Bridge (Phase 10):**
   - Implement `AutomationScheduler` backed by SQLite (`automations` + `automation_runs` matching `012_automations.sql`), `load_skill` TOML manifests, and HTTP MCP client adapter (`SSRF`-validated).
   - Enforce `ToolEngine` confirmation gates: scheduled/skill/MCP mutations generate pending `ToolProposal`s + audit rows rather than silently mutating user state unless explicitly pre-authorized by user-created automation rules.

---

## 4. Verification & Evidence Requirements

- **Runtime Dependencies:** Zero new PyPI packages required; uses Python 3.12 stdlib (`sqlite3` FTS5, `tomllib`, `ipaddress`, `re`, `threading`) + existing `.venv` packages (`fastapi`, `httpx`, `pydantic`, `pytest`).
- **Regression Gate:** Existing 26 `services/ai-brain` tests and 16 `services/voice-agent` tests must remain green after every slice.
- **Documentation Sync:** After each verified slice, update `docs/IMPLEMENTATION_STATUS.md`, `docs/FEATURE_MATRIX.md`, `docs/TODO.md`, and corresponding `docs/phases/PHASE_*.md`.
