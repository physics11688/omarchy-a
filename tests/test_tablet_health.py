import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HEALTH = ROOT / 'desktop/shell/bin/omarchy-tablet-health'
verify = runpy.run_path(str(ROOT / 'tools/restore-desktop.py'))['verify']


class TabletHealth(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bin = self.root / 'bin'
        self.free(2**21)
        self.program('omarchy-notification-send', 'printf "%s\\n" "$*" >> "$NOTIFIED"')

    def write(self, path, text):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def program(self, name, body):
        self.write('bin/' + name, '#!/bin/bash\n' + body + '\n')
        (self.bin / name).chmod(0o755)

    def free(self, kib):
        self.program('df', f'printf "Filesystem 1024-blocks Used Available Capacity Mounted\\n/dev/x 9 9 {kib} 9%% /\\n"')

    def health(self, *args, language='en', status=0, **extra):
        self.write('language', language)
        env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', OMARCHY_HEALTH_ROOT=str(self.root),
                   OMARCHY_LANGUAGE_FILE=str(self.root / 'language'), XDG_RUNTIME_DIR=str(self.root),
                   NOTIFIED=str(self.root / 'notified'), **extra)
        ran = subprocess.run([HEALTH, *args], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(ran.returncode, status, ran.stderr)
        self.assertEqual(ran.stderr, '')
        return ran.stdout

    def notified(self):
        file = self.root / 'notified'
        return file.read_text() if file.exists() else ''

    def test_unknown_is_not_a_warning(self):
        self.write('sys/class/thermal/thermal_zone0/temp', '70000')
        self.write('proc/meminfo', 'MemTotal: 1000 kB')
        self.health('--notify')
        self.assertEqual(self.notified(), '')
        self.assertIn('thermal_zone0: 70.0 °C', self.health())

    def test_pressure_and_kernel_trip(self):
        self.write('proc/meminfo', 'MemTotal: 1000 kB\nMemAvailable: 99 kB\n')
        for key, value in [('temp', '85000'), ('type', 'soc'), ('trip_point_0_type', 'passive'), ('trip_point_0_temp', '85000')]:
            self.write('sys/class/thermal/thermal_zone0/' + key, value)
        self.write('sys/power/suspend_stats/success', '3')
        self.write('sys/class/power_supply/battery/type', 'Battery')
        self.write('sys/class/power_supply/battery/capacity', '42')
        self.write('sys/class/power_supply/battery/status', 'Discharging')
        self.free(512)
        report = self.health()
        for text in ('Memory is running low', 'Less than 1 GiB', 'The tablet is hot', 'Suspend success: 3',
                     'soc: 85.0 °C', 'Battery: 42% Discharging'):
            self.assertIn(text, report)

    def test_it_says_what_draws_the_desktop(self):
        for name in ('LIBGL_ALWAYS_SOFTWARE', 'QT_QUICK_BACKEND'):
            os.environ.pop(name, None)
        self.assertIn('Drawing: GPU\n', self.health(WAYLAND_DISPLAY='wayland-0'))
        self.assertIn('processor only', self.health(WAYLAND_DISPLAY='wayland-0', LIBGL_ALWAYS_SOFTWARE='1'))

    def test_messages_follow_the_desktops_language(self):
        self.free(512)
        self.assertIn('空き容量', self.health(language='ja'))
        self.assertNotIn('空き容量', self.health(language='en'))

    def test_alert_rearms_only_after_a_clear_recovery(self):
        sent = []
        for free in (900, 900, 1100, 900, 4096, 900):
            self.free(free * 1024)
            self.health('--notify')
            sent.append(self.notified().count('Less than 1 GiB'))
        # 1100 MiB is above the limit but not a recovery: 900 again is no news.
        self.assertEqual(sent, [1, 1, 1, 1, 1, 2])

    def test_a_notification_that_failed_is_sent_again(self):
        self.free(512)
        self.program('omarchy-notification-send', 'exit 1')
        self.health('--notify', status=1)
        self.program('omarchy-notification-send', 'printf "%s\\n" "$*" >> "$NOTIFIED"')
        self.health('--notify')
        self.assertIn('Less than 1 GiB', self.notified())

    def test_the_periodic_check_starts_no_interpreter(self):
        self.assertTrue(HEALTH.read_text().startswith('#!/bin/bash\n'))
        self.assertNotIn('python', HEALTH.read_text())

    def test_recovery_rejects_changed_bytes_and_paths(self):
        name = 'omarchy-a-1-1-aarch64.pkg.tar.zst'
        self.write(name, 'abc')
        data = dict(name='omarchy-a', architecture='aarch64', file=name, bytes=3,
                    sha256=hashlib.sha256(b'abc').hexdigest())
        self.write('package.json', json.dumps(data))
        self.assertEqual(verify(self.root), self.root / name)
        self.write(name, 'abd')
        with self.assertRaises(ValueError):
            verify(self.root)
        self.write('package.json', json.dumps(dict(data, file='../' + name)))
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_battery_service_uses_packaged_notifier(self):
        shell = ROOT / 'desktop/shell'
        service = (shell / 'shell/plugins/services/battery/Service.qml').read_text()
        self.assertNotIn('"omarchy-battery-low"', service)
        self.assertIn('"omarchy-notification-send", "-u", "critical"', service)
        self.assertTrue((shell / 'bin/omarchy-notification-send').is_file())
