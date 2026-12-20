#!/usr/bin/env bash
# Run from apps/mobile. Keep build failures visible; retry only the Maven/Gradle
# HTTP 429 dependency-download failure observed on GitHub-hosted runners.
set -euo pipefail

: "${NIMMY_LOG_DIR:?Set NIMMY_LOG_DIR to the verification log directory}"
mkdir -p "$NIMMY_LOG_DIR"
nimmy_combined_log="$NIMMY_LOG_DIR/build-debug.log"
: > "$nimmy_combined_log"

# The manual cloud workflow provides one validated public JSON file. Preserve
# it as one argument, including when the runner directory contains spaces.
nimmy_build_arguments=(--suppress-analytics build apk --debug --no-pub)
if [[ -n "${NIMMY_PUBLIC_CONFIG_FILE:-}" ]]; then
  test -s "$NIMMY_PUBLIC_CONFIG_FILE"
  nimmy_build_arguments+=("--dart-define-from-file=$NIMMY_PUBLIC_CONFIG_FILE")
fi

nimmy_is_retryable_rate_limit() {
  local nimmy_rate_limit_regex="^[[:space:]>]*Could not (GET|HEAD) 'https://(repo[.]maven[.]apache[.]org/maven2|plugins[.]gradle[.]org/m2)/[^']+'[.] Received status code 429 from server: Too Many Requests[[:space:]]*$"
  # Flutter can invoke Gradle again inside one command. A previous invocation's
  # 429 must not hide the final invocation's compiler failure. Within that final
  # invocation, require the last failure block to contain the dependency error,
  # and conservatively reject any compiler diagnostics alongside it.
  awk -v rate_limit_regex="$nimmy_rate_limit_regex" '
    /^[[:space:]]*Retrying Gradle Build:/ {
      rate_limited = 0
      compiler_failure = 0
      next
    }
    /^[[:space:]]*FAILURE: Build/ { rate_limited = 0 }
    $0 ~ rate_limit_regex { rate_limited = 1 }
    /[Cc]ompilation (failed|error)|[Cc]ompiler (error|failure)|[Uu]nresolved reference|[Ee]rror:|^[[:space:]]*e:|[Ff]ailed to compile/ {
      compiler_failure = 1
    }
    END { exit !(rate_limited && !compiler_failure) }
  ' "$1"
}

for nimmy_attempt in 1 2 3; do
  nimmy_attempt_log="$NIMMY_LOG_DIR/build-debug-attempt-$nimmy_attempt.log"
  printf 'Android debug build attempt %s/3\n' "$nimmy_attempt" | tee -a "$nimmy_combined_log"

  # Capture both exit codes immediately: tee must not turn a failed build green.
  set +e
  flutter "${nimmy_build_arguments[@]}" 2>&1 | tee "$nimmy_attempt_log"
  nimmy_pipeline_status=("${PIPESTATUS[@]}")
  set -e
  cat "$nimmy_attempt_log" >> "$nimmy_combined_log"

  if (( nimmy_pipeline_status[1] != 0 )); then
    exit "${nimmy_pipeline_status[1]}"
  fi
  nimmy_build_status="${nimmy_pipeline_status[0]}"
  if (( nimmy_build_status == 0 )); then
    test -s build/app/outputs/flutter-apk/app-debug.apk
    exit 0
  fi

  # Interruptions and non-matching failures preserve their original exit status.
  # Classify only the final Gradle failure, including the dependency host.
  if (( nimmy_build_status >= 128 || nimmy_attempt == 3 )) ||
    ! nimmy_is_retryable_rate_limit "$nimmy_attempt_log"; then
    exit "$nimmy_build_status"
  fi

  nimmy_delay=$((nimmy_attempt * 30))
  printf 'Dependency download was rate limited; retrying in %s seconds.\n' "$nimmy_delay" | tee -a "$nimmy_combined_log"
  sleep "$nimmy_delay"
done
