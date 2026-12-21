"""Offline regression tests; no Maven traffic or unverified JAR execution."""
from email.message import Message
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError

import pinned_maven as mod

DATA = b"pinned test artifact"
DIGEST = hashlib.sha256(DATA).hexdigest()
NAME = "test.jar"
PATH = "test/example/test.jar"


def http_error(code, retry_after=None):
    headers = Message()
    if retry_after is not None:
        headers["Retry-After"] = retry_after
    return HTTPError(mod.BASE_URL + PATH, code, "fixture", headers, io.BytesIO())


class DownloadTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.cache = Path(folder.name)
        self.destination = self.cache / NAME
        opener = patch.object(mod.urllib.request, "urlopen")
        self.open = opener.start()
        self.addCleanup(opener.stop)
        sleeper = patch.object(mod.time, "sleep")
        self.sleep = sleeper.start()
        self.addCleanup(sleeper.stop)

    def fetch(self):
        return mod.ensure_artifact(self.cache, NAME, PATH, DIGEST)

    def assert_clean(self):
        self.assertEqual(list(self.cache.iterdir()), [])

    def test_success(self):
        self.open.return_value = io.BytesIO(DATA)
        self.assertEqual(self.fetch(), self.destination)
        self.assertEqual(self.destination.read_bytes(), DATA)
        self.open.assert_called_once_with(mod.BASE_URL + PATH, timeout=45)
        self.assertEqual(list(self.cache.iterdir()), [self.destination])
        self.sleep.assert_not_called()

    def test_429_honors_retry_after(self):
        self.open.side_effect = [http_error(429, "12"), io.BytesIO(DATA)]
        self.fetch()
        self.assertEqual(self.open.call_count, 2)
        self.sleep.assert_called_once_with(12)

    def test_transient_network_and_server_errors(self):
        self.open.side_effect = [URLError("fixture"), http_error(503), io.BytesIO(DATA)]
        self.fetch()
        self.assertEqual([x.args for x in self.sleep.call_args_list], [(5.0,), (10.0,)])

    def test_retry_exhaustion_fails(self):
        self.open.side_effect = [http_error(429) for _ in range(mod.ATTEMPTS)]
        with self.assertRaises(HTTPError):
            self.fetch()
        self.assertEqual(self.open.call_count, mod.ATTEMPTS)
        self.assertEqual(self.sleep.call_count, mod.ATTEMPTS - 1)
        self.assert_clean()

    def test_permanent_http_failure_not_retried(self):
        self.open.side_effect = http_error(404)
        with self.assertRaises(HTTPError):
            self.fetch()
        self.open.assert_called_once()
        self.sleep.assert_not_called()
        self.assert_clean()

    def test_long_retry_after_fails_without_ignoring_server(self):
        self.open.side_effect = http_error(429, "120")
        with self.assertRaisesRegex(RuntimeError, "longer retry interval"):
            self.fetch()
        self.open.assert_called_once()
        self.sleep.assert_not_called()
        self.assert_clean()

    def test_invalid_retry_after_uses_backoff(self):
        self.open.side_effect = [http_error(429, "not-a-date"), io.BytesIO(DATA)]
        self.fetch()
        self.sleep.assert_called_once_with(5.0)

    def test_cache_hit_verified_without_network(self):
        self.destination.write_bytes(DATA)
        self.assertEqual(self.fetch(), self.destination)
        self.open.assert_not_called()

    def test_corrupt_cache_rejected(self):
        self.destination.write_bytes(b"untrusted")
        with self.assertRaisesRegex(RuntimeError, "checksum mismatch"):
            self.fetch()
        self.open.assert_not_called()

    def test_corrupt_download_never_published_or_retried(self):
        self.open.return_value = io.BytesIO(b"untrusted")
        with self.assertRaisesRegex(RuntimeError, "checksum mismatch"):
            self.fetch()
        self.open.assert_called_once()
        self.sleep.assert_not_called()
        self.assert_clean()

    def test_interrupted_download_removes_partial_file(self):
        class Interrupted(io.BytesIO):
            def read(self, size=-1):
                result = super().read(3)
                if self.tell() > 3:
                    raise TimeoutError("fixture")
                return result
        self.open.side_effect = [Interrupted(DATA), io.BytesIO(DATA)]
        self.fetch()
        self.sleep.assert_called_once_with(5.0)
        self.assertEqual(list(self.cache.iterdir()), [self.destination])
        self.assertEqual(self.destination.read_bytes(), DATA)


if __name__ == "__main__":
    unittest.main()
