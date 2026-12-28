"""Check the optional Japanese launcher with a fake input method."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'desktop/shell/bin/omarchy-japanese'


class JapaneseSession(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = dict(PATH=f"{tmp.name}:/usr/bin:/bin", WAYLAND_DISPLAY='wayland-1',
                        DBUS_SESSION_BUS_ADDRESS='fake', HOME=tmp.name)
        self.program('fcitx5', 'touch "$HOME/started"')
        self.program('fcitx5-remote', '''
case "$1" in
  -s) test "$2" = mozc ;;
  -n) echo "${METHOD:-mozc}" ;;
  *) if test -e "$HOME/started"; then echo 1; else echo 0; fi ;;
esac''')
        self.program('editor', 'echo "$GTK_IM_MODULE $QT_IM_MODULE $1"')

    def program(self, name, body):
        path = self.root / name
        path.write_text('#!/bin/sh\n' + body + '\n')
        path.chmod(0o755)

    def launch(self):
        return subprocess.run(['bash', str(SCRIPT), 'editor', '日本語 メモ'],
                              env=self.env, timeout=5, text=True, capture_output=True)

    def test_passes_app_arguments_and_im_modules(self):
        result = self.launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), 'fcitx fcitx 日本語 メモ')

    def test_missing_mozc_does_not_claim_success(self):
        self.env['METHOD'] = 'keyboard-us'
        result = self.launch()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Mozc', result.stderr)

    def test_no_daemon_in_ssh_session(self):
        del self.env['WAYLAND_DISPLAY']
        self.assertNotEqual(self.launch().returncode, 0)
        self.assertFalse((self.root / 'started').exists())
