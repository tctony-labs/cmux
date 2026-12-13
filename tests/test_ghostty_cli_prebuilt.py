"""Exercise the Xcode helper entry point without network access or a Zig toolchain."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SHA = 'a' * 40


class GhosttyCLITests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        scripts = self.root / 'scripts'
        scripts.mkdir()
        self.script = scripts / 'build-ghostty-cli-helper.sh'
        shutil.copy2(ROOT / 'scripts' / self.script.name, self.script)
        (self.root / 'ghostty').mkdir()
        (self.root / 'ghostty/build.zig').touch()

        self.asset = self.root / 'asset'
        self.asset.write_bytes(b'arm64 fixture')
        digest = hashlib.sha256(self.asset.read_bytes()).hexdigest()
        self.manifest = scripts / 'ghosttykit-checksums.txt'
        self.manifest.write_text(f'{SHA} {"b" * 64} {digest}\n')
        self.output = self.root / 'App Bundle/bin/ghostty'
        self.requests = self.root / 'requests'

        self.env = dict(
            PATH=f'{scripts}:/usr/bin:/bin',
            HOME=str(self.root),
            CMUX_GHOSTTYKIT_REQUIRE_PREBUILT='1',
            TEST_ROOT=str(self.root),
        )
        self.stub('uname', 'echo arm64\n')
        self.stub('git', f'''case "$*" in
  *rev-parse*) echo {SHA} ;;
  *status*) echo "${{TEST_DIRTY:-}}" ;;
esac
''')
        self.stub('curl', '''echo "${!#}" >> "$TEST_ROOT/requests"
if [[ "${TEST_OFFLINE:-}" == 1 ]]; then exit 22; fi
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -o ]]; then
    cp "$TEST_ROOT/asset" "$2"
    exit 0
  fi
  shift
done
exit 1
''')
        self.stub('lipo', 'echo "${TEST_ARCH:-arm64}"\n')
        self.stub('zig', 'touch "$TEST_ROOT/zig-called"\nexit 1\n')

    def stub(self, name, body):
        path = self.script.parent / name
        path.write_text('#!/bin/bash\nset -eu\n' + body)
        path.chmod(0o755)

    def run_entry(self, success, *options):
        result = subprocess.run(
            [self.script, *options, '--output', self.output],
            env=self.env, text=True, capture_output=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        self.assertFalse((self.root / 'zig-called').exists())
        if success:
            self.assertEqual(self.output.read_bytes(), b'arm64 fixture')
            self.assertTrue(os.access(self.output, os.X_OK))
        else:
            self.assertFalse(self.output.exists())

    def test_xcode_download_then_offline_reuse(self):
        self.run_entry(True, '--target', 'aarch64-macos')
        self.output.write_bytes(b'changed by signing')
        self.env['TEST_OFFLINE'] = '1'
        del self.env['CMUX_GHOSTTYKIT_REQUIRE_PREBUILT']
        self.run_entry(True)
        url = f'https://github.com/tctony-labs/ghostty/releases/download/xcframework-{SHA}'
        self.assertEqual(self.requests.read_text().splitlines(), [
            f'{url}/ghostty-cli-{SHA}-macos-arm64',
        ])

    def test_corrupt_cache_is_replaced(self):
        self.run_entry(True, '--target', 'aarch64-macos')
        cached = next((self.root / '.cache').rglob('ghostty-cli-*'))
        cached.write_bytes(b'corrupt')
        self.run_entry(True, '--target', 'aarch64-macos')
        self.assertEqual(len(self.requests.read_text().splitlines()), 2)

    def test_missing_cli_pin(self):
        self.manifest.write_text(f'{SHA} {"b" * 64}\n')
        self.run_entry(False, '--target', 'aarch64-macos')
        self.assertFalse(self.requests.exists())

    def test_bad_download_is_not_cached(self):
        self.asset.write_bytes(b'wrong bytes')
        self.run_entry(False, '--target', 'aarch64-macos')
        self.asset.write_bytes(b'arm64 fixture')
        self.run_entry(True, '--target', 'aarch64-macos')
        self.assertEqual(len(self.requests.read_text().splitlines()), 2)

    def test_wrong_architecture(self):
        self.env['TEST_ARCH'] = 'x86_64'
        self.run_entry(False, '--target', 'aarch64-macos')
        self.assertFalse(list((self.root / '.cache').rglob('ghostty-cli-*')))

    def test_download_failure(self):
        self.env['TEST_OFFLINE'] = '1'
        self.run_entry(False, '--target', 'aarch64-macos')

    def test_ci_rejects_dirty_checkout_or_stub(self):
        self.env['TEST_DIRTY'] = ' M build.zig'
        self.run_entry(False, '--target', 'aarch64-macos')
        del self.env['TEST_DIRTY']
        self.env['CMUX_SKIP_ZIG_BUILD'] = '1'
        self.run_entry(False, '--target', 'aarch64-macos')
        self.assertFalse(self.requests.exists())


if __name__ == '__main__':
    unittest.main()
