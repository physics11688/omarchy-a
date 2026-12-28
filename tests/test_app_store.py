"""Flatpak store integration without contacting the host's package manager."""
import base64
import configparser
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from release.package import local_recipe

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / 'desktop/shell'
SESSION = ROOT / 'desktop/configuration/login-session'
REMOTE = ROOT / 'system/overlay/usr/share/flatpak/remotes.d/flathub.flatpakrepo'


class Store(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.bin = self.home / 'bin'
        self.bin.mkdir()
        self.env = dict(HOME=str(self.home), PATH=f'{self.bin}:/usr/bin:/bin',
                        XDG_DATA_HOME=str(self.home / 'my data'))

    def fake(self, name, body):
        file = self.bin / name
        file.write_text('#!/bin/sh\n' + body + '\n')
        file.chmod(0o755)

    def shell(self, *args):
        return subprocess.run(['bash', *args], env=self.env, timeout=5, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True, check=True).stdout

    def test_store_only_in_arm64_package(self):
        recipe = '''pkgver=1
_commit=old
depends_aarch64=(mesa)
depends_armv7h=(original)
source=("test"
)
sha256sums=('abc'
)
'''
        source = local_recipe(recipe, '2', '0' * 64)
        output = self.shell('-c', source + 'echo "${depends_aarch64[*]}"; echo "${depends_armv7h[*]}"')
        self.assertEqual(output.splitlines(), ['mesa gnome-software flatpak xdg-desktop-portal-gtk', 'original'])

    def test_flathub_definition(self):
        config = configparser.ConfigParser(interpolation=None)
        config.read(REMOTE)
        repo = config['Flatpak Repo']
        self.assertEqual(repo['Url'], 'https://dl.flathub.org/repo/')
        key = base64.b64decode(repo['GPGKey'], validate=True)
        self.assertEqual(hashlib.sha256(key).hexdigest(), '8bdc20abc4e19c0796460beb5bfe0e7aa4138716999e19c6f2dbdd78cc41aeaa')

    def test_menu_preserves_native_package_picker(self):
        lines = (SHELL / 'default/omarchy/omarchy-menu.jsonc').read_text().splitlines()
        for group, mode in [('install', 'overview'), ('remove', 'installed'), ('update', 'updates')]:
            line, = [x for x in lines if x.strip().startswith(f'"{group}.store":')]
            item = json.loads('{' + line.rstrip(',') + '}')[group + '.store']
            self.assertEqual(item['action'], 'gnome-software --mode=' + mode)
            self.assertIn('omarchy-cmd-present flatpak', item['when'])
        self.assertTrue(any('omarchy-pkg-install' in x for x in lines))

    def test_export_path_is_idempotent_and_preserves_custom_dirs(self):
        self.fake('flatpak', 'exit 0')
        self.fake('systemctl', 'echo "$XDG_DATA_DIRS"')
        self.env['XDG_DATA_DIRS'] = '/opt/local/share:/usr/share'
        text = SESSION.read_text()
        start = text.index('if command -v flatpak')
        block = text[start:text.index('# Services such as PipeWire', start)]
        output = self.shell('-c', 'set -euo pipefail\n' + block * 2)
        expected = self.env['XDG_DATA_HOME'] + '/flatpak/exports/share:/var/lib/flatpak/exports/share:/opt/local/share:/usr/share'
        self.assertEqual(output.splitlines(), [expected, expected])

    def export_app(self):
        share = Path(self.env['XDG_DATA_HOME']) / 'flatpak/exports/share'
        self.env['XDG_DATA_DIRS'] = str(share)
        apps = share / 'applications'
        apps.mkdir(parents=True)
        entry = self.home / 'real.desktop'
        entry.write_text('[Desktop Entry]\nNoDisplay=true\nX-Flatpak=org.example.Editor\n')
        (apps / 'org.example.Editor-extra.desktop').symlink_to(entry)
        (apps / 'broken.desktop').symlink_to(self.home / 'missing')
        return apps

    def test_linked_entry_and_user_override(self):
        self.export_app()
        scan = SHELL / 'shell/services/desktop-entries.sh'
        self.assertEqual(self.shell(scan), 'hidden\torg.example.Editor-extra\n')
        user = Path(self.env['XDG_DATA_HOME']) / 'applications'
        user.mkdir()
        (user / 'org.example.Editor-extra.desktop').write_text('[Desktop Entry]\nNoDisplay=false\n')
        self.assertEqual(self.shell(scan), '')

    def test_remove_opens_app_details_without_deleting_the_link(self):
        apps = self.export_app()
        self.fake('flatpak', 'test "$*" = "info --user org.example.Editor"')
        self.fake('gnome-software', 'echo "$@"')
        result = self.shell(SHELL / 'bin/omarchy-remove-launcher-entry', 'org.example.Editor-extra')
        self.assertEqual(result.strip(), '--details=org.example.Editor')
        self.assertTrue((apps / 'org.example.Editor-extra.desktop').is_symlink())

    def test_crlf_export_uses_only_the_main_entry(self):
        self.export_app()
        (self.home / 'real.desktop').write_bytes(
            b'[Other]\r\nX-Flatpak=org.wrong.Id\r\n'
            b'[Desktop Entry]\r\nX-Flatpak=org.example.Editor\r\n')
        self.fake('flatpak', 'test "$*" = "info --user org.example.Editor"')
        self.fake('gnome-software', 'echo "$@"')
        result = self.shell(SHELL / 'bin/omarchy-remove-launcher-entry', 'org.example.Editor-extra')
        self.assertEqual(result.strip(), '--details=org.example.Editor')

    def test_failed_lookup_stops_before_unscoped_retry(self):
        apps = self.export_app()
        self.fake('flatpak', 'echo "$@" >&2; exit 7')
        self.fake('omarchy-cmd-present', 'exit 0')
        result = subprocess.run(['bash', SHELL / 'bin/omarchy-remove-launcher-entry',
                                 'org.example.Editor-extra'], env=self.env,
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(result.stderr.strip(), 'info --user org.example.Editor')
        self.assertTrue((apps / 'org.example.Editor-extra.desktop').is_symlink())

    def test_failed_gui_keeps_scope_and_app_id(self):
        self.export_app()
        self.fake('flatpak', 'exit 0')
        self.fake('gnome-software', 'exit 1')
        self.fake('omarchy-launch-floating-terminal-with-presentation',
                  'echo "$1" > "$HOME/request"')
        output = self.shell('-c', 'bash "$1" org.example.Editor-extra', 'test',
                            SHELL / 'bin/omarchy-remove-launcher-entry')
        self.assertEqual(output.strip(), 'terminal')
        import time
        request = self.home / 'request'
        for _ in range(100):
            if request.exists() and request.stat().st_size:
                break
            time.sleep(.01)
        self.assertEqual(request.read_text().strip(), 'flatpak uninstall --user org.example.Editor')

    def test_flathub_probe_rejects_empty_and_failed_catalogs(self):
        self.env['TMPDIR'] = str(self.home)
        for body, code, message in [
            ('echo org.example.App', 0, 'ARM64: 1'),
            ('exit 0', 1, '一覧'),
            ('echo "SSL certificate" >&2; exit 1', 1, '信頼済みCA'),
            ('echo "GPG signature" >&2; exit 1', 1, '署名'),
        ]:
            with self.subTest(body=body):
                self.fake('flatpak', 'test "$HOME" != "$TMPDIR" || exit 9\n'
                          'test "$2" != remote-add || exit 0\n' + body)
                result = subprocess.run(['bash', ROOT / 'tools/check-flathub.sh'],
                                        env=self.env, capture_output=True,
                                        text=True, timeout=5)
                self.assertEqual(result.returncode, code)
                self.assertIn(message, result.stdout + result.stderr)
                self.assertEqual(list(self.home.iterdir()), [self.bin])
