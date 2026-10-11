"""Exercise the real update shell flow with local download/install fixtures."""
import io
import os
from pathlib import Path
import plistlib
import subprocess
import tarfile
import tempfile
import unittest


class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='quota-update-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.archive = self.root / 'source.tar.gz'
        self.log = self.root / 'defaults.log'
        self.marker = self.root / 'installed'
        self.env = dict(os.environ, TMPDIR=str(self.root),
                        QUOTA_TEST_ARCHIVE=str(self.archive),
                        QUOTA_TEST_LOG=str(self.log), QUOTA_TEST_MARKER=str(self.marker))
        curl = self.stub('curl', '''
if [ "$QUOTA_TEST_MODE" = download-fail ]; then exit 22; fi
for last; do :; done
/bin/cp "$QUOTA_TEST_ARCHIVE" "$last"
''')
        defaults = self.stub('defaults', 'printf "%s\\n" "$*" >> "$QUOTA_TEST_LOG"')
        opener = self.stub('open', 'exit 0')
        source = Path(__file__).with_name('update.sh').read_text()
        source = source.replace('/usr/bin/curl', str(curl)).replace('/usr/bin/defaults', str(defaults))
        source = source.replace('/usr/bin/open', str(opener))
        self.script = self.root / 'update.sh'
        self.script.write_text(source)
        self.make_archive()

    def stub(self, name, body):
        path = self.root / name
        path.write_text('#!/bin/bash\n' + body + '\n')
        path.chmod(0o755)
        return path

    def make_archive(self, version='2.0'):
        installer = b'''#!/bin/bash
if [ "$QUOTA_TEST_MODE" = install-fail ]; then exit 1; fi
printf installed > "$QUOTA_TEST_MARKER"
'''
        with tarfile.open(self.archive, 'w:gz') as archive:
            for name, data, mode in (
                ('repo/Info.plist', plistlib.dumps({'CFBundleShortVersionString': version}), 0o644),
                ('repo/scripts/install.sh', installer, 0o755),
            ):
                item = tarfile.TarInfo(name)
                item.size = len(data)
                item.mode = mode
                archive.addfile(item, io.BytesIO(data))

    def run_update(self, mode):
        result = subprocess.run(['/bin/bash', str(self.script), '2.0',
                                 str(self.root / 'fixture.app'), 'quota-test'],
                                env=dict(self.env, QUOTA_TEST_MODE=mode),
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(list(self.root.glob('codex-quota-bar-update.*')), [])
        self.assertNotIn('write ', self.log.read_text() if self.log.exists() else '')
        return result.returncode

    def test_download_failure_then_same_version_succeeds(self):
        self.assertNotEqual(self.run_update('download-fail'), 0)
        self.assertEqual(self.run_update('success'), 0)
        self.assertTrue(self.marker.exists())

    def test_install_failure_then_same_version_succeeds(self):
        self.assertNotEqual(self.run_update('install-fail'), 0)
        self.assertEqual(self.run_update('success'), 0)
        self.assertTrue(self.marker.exists())

    def test_version_race_can_retry(self):
        self.make_archive('2.1')
        self.assertNotEqual(self.run_update('success'), 0)
        self.make_archive('2.0')
        self.assertEqual(self.run_update('success'), 0)

    def test_invalid_archive_does_not_install(self):
        self.archive.write_bytes(b'invalid archive')
        self.assertNotEqual(self.run_update('success'), 0)
        self.assertFalse(self.marker.exists())


if __name__ == '__main__':
    unittest.main()
