"""Japanese typing: what a new user has, and omarchy-setup-input."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[1]
SCRIPT = PROJECT / 'desktop/shell/bin/omarchy-setup-input'


class SetupInput(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.profile = self.root / '.config/fcitx5/profile'
        for name in ('fcitx5', 'fcitx5-remote', 'omarchy-pkg-add'):
            self.program(name, f'echo "{name} $*" >> "$HOME/calls"')
        self.program('pidof', 'exit 1')

    def program(self, name, body):
        path = self.root / 'bin' / name
        path.parent.mkdir(exist_ok=True)
        path.write_text('#!/bin/sh\n' + body + '\n')
        path.chmod(0o755)

    def run_it(self, *args):
        return subprocess.run(['bash', str(SCRIPT), *args], text=True, capture_output=True, timeout=20,
                              env={'PATH': f'{self.root}/bin:{os.environ["PATH"]}', 'HOME': str(self.root)})

    def calls(self):
        path = self.root / 'calls'
        return path.read_text() if path.exists() else ''

    def test_the_login_starts_what_is_set_up_and_nothing_else(self):
        self.assertEqual(self.run_it('start').returncode, 0)
        self.profile.parent.mkdir(parents=True)
        self.profile.write_text('[Groups/0]\nName=Default\nDefaultIM=keyboard-us\n\n[Groups/0/Items/0]\nName=keyboard-us\n')
        self.assertEqual(self.run_it('start').returncode, 0)
        self.assertEqual(self.calls(), '')
        # The profile a new user has.
        self.profile.write_text((PROJECT / 'desktop/configuration/fcitx5-profile').read_text())
        self.assertEqual(self.run_it('start').returncode, 0)
        self.assertRegex(self.calls(), r'^fcitx5 -d --disable=')

    def test_the_method_is_the_languages_unless_named(self):
        ran = self.run_it()
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertIn('omarchy-pkg-add fcitx5-mozc\n', self.calls())
        self.assertEqual(self.profile.read_text(), (PROJECT / 'desktop/configuration/fcitx5-profile').read_text())
        (self.root / '.config/omarchy').mkdir()
        (self.root / '.config/omarchy/language').write_text('ko\n')
        self.assertEqual(self.run_it().returncode, 0)
        self.assertIn('DefaultIM=hangul', self.profile.read_text())
        self.assertIn('DefaultIM=mozc', (self.profile.parent / 'profile.bak').read_text())
        self.assertEqual(self.run_it('off').returncode, 0)
        self.assertFalse(self.profile.exists())
        self.assertNotEqual(self.run_it('klingon').returncode, 0)

    def test_the_bar_shows_it(self):
        bar = json.loads((PROJECT / 'desktop/shell/config/omarchy/shell.json').read_text())['bar']['layout']['right']
        self.assertIn('omarchy.input-method', [widget['id'] for widget in bar])


if __name__ == '__main__':
    unittest.main()
