"""omarchy-wifi-add: what it accepts, and that the password is on no command line."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'desktop/shell/bin/omarchy-wifi-add'

# Keeps the password it is given on its input and says it back; logs every argument.
NMCLI = r'''#!/bin/bash
echo "$*" >> "$HOME/calls"
case "$*" in
  *'connection edit '*) sed -n 's/^set 802-11-wireless-security.psk //p' > "$HOME/key" ;;
  *'802-11-wireless-security.psk'*) cat "$HOME/key" ;;
  *'UUID,TYPE connection show') printf 'old:802-11-wireless\nspot:802-11-wireless\nwire:802-3-ethernet\n' ;;
  *'802-11-wireless.mode connection show old') printf 'うちの Wi-Fi\ninfrastructure\n' ;;
  *'802-11-wireless.mode connection show spot') printf 'うちの Wi-Fi\nap\n' ;;
  *'device wifi list'*) printf '%s\n' "$SCAN" ;;
  *'connection up '*) exit 4 ;;
esac
'''


class WifiAdd(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / 'nmcli').write_text(NMCLI)
        (self.root / 'nmcli').chmod(0o755)

    def add(self, text, scan=''):
        ran = subprocess.run(['bash', str(SCRIPT), '-'], input=text, text=True, capture_output=True, timeout=20,
                             env={'PATH': f'{self.root}:{os.environ["PATH"]}', 'HOME': str(self.root), 'SCAN': scan})
        calls = self.root / 'calls'
        return ran, calls.read_text() if calls.exists() else ''

    def test_a_network_is_saved_and_its_password_stays_off_command_lines(self):
        key = 'p@ss "w" $1 \\n'
        ran, calls = self.add(f'うちの Wi-Fi\n{key}\n')
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertEqual((self.root / 'key').read_text(), key + '\n')
        self.assertNotIn('p@ss', calls + ran.stdout + ran.stderr)
        self.assertIn('ssid うちの Wi-Fi', calls)
        self.assertIn('wifi-sec.key-mgmt wpa-psk', calls)
        # The same name again replaces the network, never the tablet's own hotspot.
        self.assertIn('connection delete old', calls)
        self.assertNotIn('delete spot', calls)

    def test_wpa3_only_and_open_networks(self):
        self.assertIn('key-mgmt sae', self.add('Home\nlong enough\n', 'WPA3:Home')[1])
        (self.root / 'calls').unlink()
        ran, calls = self.add('Cafe\n\n')
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertNotIn('key-mgmt', calls)

    def test_what_no_network_can_have_is_refused(self):
        for text in ('\n\n', 'x' * 33 + '\n\n', 'Home\nshort\n', 'Home\n' + 'y' * 65 + '\n'):
            ran, calls = self.add(text)
            self.assertNotEqual(ran.returncode, 0, text)
            self.assertEqual(calls, '')


if __name__ == '__main__':
    unittest.main()
