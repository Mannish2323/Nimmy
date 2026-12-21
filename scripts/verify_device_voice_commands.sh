#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
kotlinc "$root/apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/DeviceVoiceCommands.kt" "$root/scripts/device_voice_commands_test.kt" -include-runtime -d "$out/tests.jar"
java -jar "$out/tests.jar"
