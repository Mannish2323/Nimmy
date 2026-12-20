"""
🟣 NIMMY AI Brain — FastAPI Application
========================================
Core cognitive backend service for Nimmy.
Orchestrates LLM function calling, semantic memory retrieval, controlled tool
proposals/execution, task intelligence, summarization, and voice tokens.
"""

from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .config import settings
from .routers import automations, chat, chat_stream, intelligence, memory, skills, summarize, tasks, tools, voice
from .services.auth_guard import AuthContext, resolve_auth_context
from .services.memory_vault import memory_vault
from .services.security import RateLimitConfig, RateLimiter
from .services.storage_store import nimmy_store

app = FastAPI(
    title="Nimmy AI Brain",
    description="Cognitive AI/ML backend service for Nimmy multi-platform personal AI OS",
    version=settings.VERSION,
    docs_url="/docs",
    redoc_url="/redoc",
)

allow_creds = "*" not in settings.CORS_ORIGINS
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=allow_creds,
    allow_methods=["*"],
    allow_headers=["*"],
)

api_rate_limiter = RateLimiter(
    RateLimitConfig(
        requests_per_minute=settings.NIMMY_API_RATE_LIMIT_PER_MIN,
        burst_size=settings.NIMMY_API_RATE_LIMIT_BURST,
        enabled=settings.NIMMY_API_RATE_LIMIT_ENABLED,
    )
)
app.state.rate_limiter = api_rate_limiter


@app.middleware("http")
async def enforce_api_rate_limit(request: Request, call_next):
    if request.url.path.startswith("/api/v1/"):
        device_id = request.headers.get("x-nimmy-device-id", "").strip()
        auth_header = request.headers.get("authorization", "").strip()
        client_host = request.client.host if request.client else "unknown"
        bucket_key = device_id or (f"auth:{hash(auth_header)}" if auth_header else client_host)
        allowed, retry_after = api_rate_limiter.check(bucket_key)
        if not allowed:
            return JSONResponse(
                status_code=429,
                content={
                    "detail": {
                        "code": "rate_limit_exceeded",
                        "message": "Too many requests. Please slow down.",
                    }
                },
                headers={"Retry-After": str(max(1, int(retry_after) + 1))},
            )
    return await call_next(request)

app.include_router(chat.router, prefix="/api/v1/chat", tags=["Chat & Cognition"])
app.include_router(chat_stream.router, prefix="/api/v1/chat", tags=["Chat & Cognition"])
app.include_router(tools.router, prefix="/api/v1/tools", tags=["Controlled Tools & Audit"])
app.include_router(memory.router, prefix="/api/v1/memory", tags=["Semantic Memory"])
app.include_router(summarize.router, prefix="/api/v1/summarize", tags=["Summarization"])
app.include_router(tasks.router, prefix="/api/v1/tasks", tags=["Task Intelligence"])
app.include_router(intelligence.router)
app.include_router(voice.router, prefix="/api/v1/voice", tags=["Voice Transport"])
app.include_router(skills.router, prefix="/api/v1/skills", tags=["Skills & Day Planning"])
app.include_router(automations.router, prefix="/api/v1/automations", tags=["Phase 10 Automations & Skills"])


@app.get("/")
async def root():
    return {
        "service": settings.SERVICE_NAME,
        "status": "online",
        "version": settings.VERSION,
        "model": settings.GEMINI_MODEL,
        "endpoints": [
            "/api/v1/chat",
            "/api/v1/tools/execute",
            "/api/v1/tools/cancel",
            "/api/v1/tools/audit",
            "/api/v1/tools/agenda",
            "/api/v1/memory",
            "/api/v1/summarize",
            "/api/v1/tasks",
            "/api/v1/tasks/parse",
            "/api/v1/intelligence/what-happened",
            "/api/v1/intelligence/correct",
            "/api/v1/intelligence/recording/extract-candidates",
            "/api/v1/voice/token",
            "/api/v1/voice/status",
            "/api/v1/skills/plan-day",
            "/api/v1/skills/daily-briefing",
            "/api/v1/skills/smart-suggest",
            "/api/v1/skills/mood-check",
            "/api/v1/skills/language-tutor",
            "/api/v1/automations",
            "/api/v1/automations/run-due",
            "/api/v1/automations/skills/preview",
            "/api/v1/automations/mcp/discover",
        ],
    }


@app.get("/health")
async def health():
    return {
        "status": "healthy",
        "service": settings.SERVICE_NAME,
        "version": settings.VERSION,
    }


@app.get("/telemetry")
async def telemetry(auth: AuthContext = Depends(resolve_auth_context)):
    return {
        "service": settings.SERVICE_NAME,
        "user_scope": auth.user_id,
        "auth_mode": auth.auth_mode,
        "memory_nodes_count": len(memory_vault.list_all(user_id=auth.user_id)),
        "pending_tasks_count": len(
            [t for t in nimmy_store.list_tasks(auth.user_id, limit=200) if t.get("status") != "done"]
        ),
        "pending_reminders_count": len(nimmy_store.list_reminders(auth.user_id, limit=200)),
        "gemini_api_configured": bool(settings.GEMINI_API_KEY),
        "ollama_configured": bool(settings.OLLAMA_HOST),
        "openai_compat_configured": bool(settings.OPENAI_COMPAT_HOST),
        "llm_provider_mode": settings.NIMMY_LLM_PROVIDER,
        "trace_stats": nimmy_store.get_trace_stats(auth.user_id),
        "supabase_configured": bool(settings.SUPABASE_URL and settings.SUPABASE_ANON_KEY),
        "model_in_use": settings.GEMINI_MODEL,
        "status": "operational",
    }
