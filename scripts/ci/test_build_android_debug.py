#!/usr/bin/env python3
"""Exercise CI retry decisions without network access, Flutter, or real sleeps."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("build_android_debug.sh")
RATE_LIMIT = (
    "                  > Could not GET 'https://repo.maven.apache.org/maven2/"
    "org/jetbrains/kotlin/kotlin-gradle-plugins-bom/2.2.20/"
    "kotlin-gradle-plugins-bom-2.2.20.pom'. Received status code 429 from server: "
    "Too Many Requests"
)


class AndroidBuildRetryTest(unittest.TestCase):
    def run_build(self, outcomes, *, cloud_config=False, missing_config=False):
        with tempfile.TemporaryDirectory(prefix="nimmy-build-retry-") as tmp:
            root = Path(tmp)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            outcomes_dir = root / "outcomes"
            outcomes_dir.mkdir()
            for index, (code, output) in enumerate(outcomes, 1):
                (outcomes_dir / f"{index}.status").write_text(str(code))
                (outcomes_dir / f"{index}.log").write_text(output + "\n")
            flutter = bin_dir / "flutter"
            flutter.write_text("""#!/usr/bin/env bash
set -euo pipefail
test "${*:1:5}" = '--suppress-analytics build apk --debug --no-pub'
if [[ -n "${NIMMY_TEST_PUBLIC_CONFIG_FILE:-}" ]]; then
  test "$#" = 6
  test "$6" = "--dart-define-from-file=$NIMMY_TEST_PUBLIC_CONFIG_FILE"
else
  test "$#" = 5
fi
nimmy_count=0
if [[ -f "$NIMMY_TEST_ROOT/count" ]]; then
  nimmy_count=$(cat "$NIMMY_TEST_ROOT/count")
fi
nimmy_count=$((nimmy_count + 1))
printf '%s' "$nimmy_count" > "$NIMMY_TEST_ROOT/count"
cat "$NIMMY_TEST_ROOT/outcomes/$nimmy_count.log"
nimmy_status=$(cat "$NIMMY_TEST_ROOT/outcomes/$nimmy_count.status")
if [[ "$nimmy_status" == 0 ]]; then
  mkdir -p build/app/outputs/flutter-apk
  printf 'test fixture APK' > build/app/outputs/flutter-apk/app-debug.apk
fi
exit "$nimmy_status"
""")
            flutter.chmod(0o755)
            sleep = bin_dir / "sleep"
            sleep.write_text("""#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$NIMMY_TEST_ROOT/delays"
""")
            sleep.chmod(0o755)
            env = dict(os.environ)
            env.pop("NIMMY_PUBLIC_CONFIG_FILE", None)
            env.pop("NIMMY_TEST_PUBLIC_CONFIG_FILE", None)
            env.update(
                PATH=str(bin_dir) + os.pathsep + env["PATH"],
                NIMMY_LOG_DIR=str(root / "logs"),
                NIMMY_TEST_ROOT=str(root),
            )
            if cloud_config or missing_config:
                public_config = root / "public config$(literal).json"
                if not missing_config:
                    public_config.write_text('{"NIMMY_AI_GATEWAY_MODE":"chat_only"}')
                env["NIMMY_PUBLIC_CONFIG_FILE"] = str(public_config)
                env["NIMMY_TEST_PUBLIC_CONFIG_FILE"] = str(public_config)
            result = subprocess.run(
                ["bash", str(SCRIPT)], cwd=root, env=env,
                text=True, capture_output=True, timeout=10,
            )
            count = int((root / "count").read_text()) if (root / "count").exists() else 0
            delays_path = root / "delays"
            delays = delays_path.read_text().splitlines() if delays_path.exists() else []
            logs = {
                path.name: path.read_text()
                for path in (root / "logs").glob("*.log")
            }
            return result, count, delays, logs

    def test_success_does_not_retry(self):
        result, count, delays, logs = self.run_build([(0, "Built APK")])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])
        self.assertIn("Built APK", logs["build-debug-attempt-1.log"])

    def test_cloud_config_is_one_literal_argument_on_every_retry(self):
        result, count, delays, _ = self.run_build(
            [(1, RATE_LIMIT), (0, "Built APK")], cloud_config=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(count, 2)
        self.assertEqual(delays, ["30"])

    def test_missing_cloud_config_fails_before_flutter(self):
        result, count, delays, _ = self.run_build([(0, "Built APK")], missing_config=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(count, 0)
        self.assertEqual(delays, [])

    def test_rate_limit_then_success_keeps_both_attempts(self):
        result, count, delays, logs = self.run_build([(1, RATE_LIMIT), (0, "Built APK")])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(count, 2)
        self.assertEqual(delays, ["30"])
        self.assertIn(RATE_LIMIT, logs["build-debug-attempt-1.log"])
        self.assertIn("Built APK", logs["build-debug-attempt-2.log"])
        self.assertIn(RATE_LIMIT, logs["build-debug.log"])
        self.assertIn("Built APK", logs["build-debug.log"])

    def test_compiler_failure_returns_original_status_immediately(self):
        result, count, delays, _ = self.run_build([(17, "Compilation failed: unresolved reference")])
        self.assertEqual(result.returncode, 17)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])

    def test_earlier_internal_rate_limit_cannot_hide_final_compiler_failure(self):
        output = RATE_LIMIT + "\nRetrying Gradle Build: #1\nCompilation failed: unresolved reference"
        result, count, delays, _ = self.run_build([(17, output), (0, "Built APK")])
        self.assertEqual(result.returncode, 17)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])

    def test_mixed_final_failure_is_not_retried(self):
        output = RATE_LIMIT + "\nCompilation failed: unresolved reference"
        result, count, delays, _ = self.run_build([(17, output), (0, "Built APK")])
        self.assertEqual(result.returncode, 17)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])

    def test_later_failure_block_without_rate_limit_is_not_retried(self):
        output = (
            "FAILURE: Build failed with an exception.\n" + RATE_LIMIT
            + "\nFAILURE: Build failed with an exception.\nSigning configuration missing"
        )
        result, count, delays, _ = self.run_build([(17, output), (0, "Built APK")])
        self.assertEqual(result.returncode, 17)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])

    def test_final_internal_rate_limit_can_recover(self):
        output = (
            "FAILURE: Build failed with an exception.\n" + RATE_LIMIT
            + "\nRetrying Gradle Build: #1, wait time: 100ms\n"
            + "FAILURE: Build failed with an exception.\n" + RATE_LIMIT
        )
        result, count, delays, _ = self.run_build([(1, output), (0, "Built APK")])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(count, 2)
        self.assertEqual(delays, ["30"])

    def test_rate_limit_exhaustion_fails_after_three_attempts(self):
        result, count, delays, logs = self.run_build([(9, RATE_LIMIT)] * 3)
        self.assertEqual(result.returncode, 9)
        self.assertEqual(count, 3)
        self.assertEqual(delays, ["30", "60"])
        self.assertEqual(len([name for name in logs if "attempt-" in name]), 3)

    def test_unrelated_host_rate_limit_does_not_retry(self):
        output = RATE_LIMIT.replace("repo.maven.apache.org", "example.invalid")
        result, count, delays, _ = self.run_build([(7, output)])
        self.assertEqual(result.returncode, 7)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])

    def test_interruption_does_not_retry_even_after_rate_limit(self):
        result, count, delays, _ = self.run_build([(130, RATE_LIMIT)])
        self.assertEqual(result.returncode, 130)
        self.assertEqual(count, 1)
        self.assertEqual(delays, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
