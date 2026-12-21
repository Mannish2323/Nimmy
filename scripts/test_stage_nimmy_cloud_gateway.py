"""Local regression checks for the Vercel root-directory failure."""
from pathlib import Path
import hashlib
import importlib.util
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location('stage_gateway', Path(__file__).with_name('stage_nimmy_cloud_gateway.py'))
mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mod)


class StageTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.repo = self.root / 'repo'
        self.service = self.repo / mod.SERVICE
        self.service.mkdir(parents=True)
        (self.service / 'app.py').write_text('from fastapi import FastAPI\napp = FastAPI()\n')
        (self.service / 'requirements.txt').write_text('fastapi==0.115.12\n')
        (self.service / '.python-version').write_text('3.12\n')
        (self.service / '.env').write_text('TEST_ONLY_DO_NOT_COPY=example\n')
        (self.repo / '.env').write_text('TEST_ONLY_DO_NOT_COPY=example\n')
        (self.service / 'private-key.txt').write_text('test-only\n')
        self.output = self.root / 'out'

    def test_flat_upload_works_with_empty_root(self):
        result = mod.stage(self.repo, self.output, 'service-root', '')
        self.assertEqual({p.name for p in self.output.iterdir()}, set(mod.FILES))
        self.assertFalse(result['deployed'])
        self.assertIsNone(result['project_root_directory'])
        self.assertEqual(result['files']['app.py'], hashlib.sha256((self.service / 'app.py').read_bytes()).hexdigest())

    def test_repository_upload_preserves_nested_root(self):
        result = mod.stage(self.repo, self.output, 'repository-root', mod.SERVICE.as_posix())
        self.assertEqual({p.name for p in (self.output / mod.SERVICE).iterdir()}, set(mod.FILES))
        self.assertEqual(set(result['files']), {str(mod.SERVICE / name) for name in mod.FILES})

    def test_actual_failed_layout_is_rejected_before_output(self):
        with self.assertRaisesRegex(ValueError, 'Root Directory'):
            mod.stage(self.repo, self.output, 'service-root', mod.SERVICE.as_posix())
        self.assertFalse(self.output.exists())

    def test_inverse_layout_mismatch_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'Root Directory'):
            mod.stage(self.repo, self.output, 'repository-root', '')
        self.assertFalse(self.output.exists())

    def test_missing_file_fails(self):
        (self.service / 'app.py').unlink()
        with self.assertRaisesRegex(ValueError, 'missing: app.py'):
            mod.stage(self.repo, self.output, 'service-root', '')
        self.assertFalse(self.output.exists())

    def test_symlinked_source_file_fails(self):
        (self.service / 'app.py').unlink()
        (self.service / 'app.py').symlink_to(self.repo / '.env')
        with self.assertRaisesRegex(ValueError, 'missing: app.py'):
            mod.stage(self.repo, self.output, 'service-root', '')
        self.assertFalse(self.output.exists())

    def test_invalid_python_syntax_fails(self):
        (self.service / 'app.py').write_text('if :\n')
        with self.assertRaises(SyntaxError):
            mod.stage(self.repo, self.output, 'service-root', '')
        self.assertFalse(self.output.exists())

    def test_wrong_python_version_fails(self):
        (self.service / '.python-version').write_text('3.13\n')
        with self.assertRaisesRegex(ValueError, 'Python 3.12'):
            mod.stage(self.repo, self.output, 'service-root', '')
        self.assertFalse(self.output.exists())

    def test_existing_output_is_preserved(self):
        self.output.mkdir()
        marker = self.output / 'keep'
        marker.write_text('original')
        with self.assertRaisesRegex(ValueError, 'already exists'):
            mod.stage(self.repo, self.output, 'service-root', '')
        self.assertEqual(marker.read_text(), 'original')

    def test_output_inside_checkout_fails(self):
        with self.assertRaisesRegex(ValueError, 'outside'):
            mod.stage(self.repo, self.repo / 'out', 'service-root', '')
        self.assertFalse((self.repo / 'out').exists())


if __name__ == '__main__':
    unittest.main()
