#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
case "${1:-}" in
  brain|worker)
    config=$(realpath "${2:?Pass the path to your server-side LiveKit .env.local}")
    [[ -r "$config" ]] || { echo 'Cannot read server environment file' >&2; exit 1; }
    if [[ $1 == brain ]]; then
      cd "$root/services/ai-brain"
      export NIMMY_VOICE_ALLOW_LOCAL=true
      exec uv run --no-project --python 3.12 --env-file "$config" --with-requirements requirements.txt python -m uvicorn app.main:app --host 127.0.0.1 --port 8001
    fi
    cd "$root/services/voice-agent"
    exec uv run --no-project --python 3.12 --env-file "$config" --with-requirements requirements.txt python -m app.agent dev
    ;;
  android)
    serial=$(adb get-serialno)
    adb -s "$serial" reverse tcp:8001 tcp:8001
    cd "$root/apps/mobile"
    exec flutter run --debug -d "$serial" --dart-define=NIMMY_VOICE_TRANSPORT=livekit --dart-define=NIMMY_AI_BASE_URL=http://127.0.0.1:8001
    ;;
  *) echo "Usage: $0 {brain ENV_FILE|worker ENV_FILE|android}" >&2; exit 2 ;;
esac
