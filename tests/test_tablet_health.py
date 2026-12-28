import hashlib
import json
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
HEALTH = ROOT / 'desktop/shell/bin/omarchy-tablet-health'
check = runpy.run_path(str(HEALTH))['check']
verify = runpy.run_path(str(ROOT / 'tools/restore-desktop.py'))['verify']


class TabletHealth(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def write(self, path, text):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def test_unknown_is_not_a_warning(self):
        self.write('sys/class/thermal/thermal_zone0/temp', '70000')
        self.write('proc/meminfo', 'MemTotal: 1000 kB')
        self.assertEqual(check(self.root, lambda p: type('Disk', (), {'free': 2**31}))[1], {})

    def test_pressure_and_kernel_trip(self):
        self.write('proc/meminfo', 'MemTotal: 1000 kB\nMemAvailable: 99 kB')
        for key, value in [('temp', '85000'), ('trip_point_0_type', 'passive'), ('trip_point_0_temp', '85000')]:
            self.write('sys/class/thermal/thermal_zone0/' + key, value)
        self.write('sys/power/suspend_stats/success', '3')
        report, issues = check(self.root, lambda p: type('Disk', (), {'free': 512}))
        self.assertEqual(set(issues), {'memory', 'disk', 'thermal'})
        self.assertIn('Suspend success: 3', report)

    def test_alert_rearms_only_after_recovery(self):
        with patch.dict('os.environ', XDG_RUNTIME_DIR=str(self.root)), patch('sys.argv', ['health', '--notify']), \
             patch('subprocess.run') as send:
            for warnings in [{'disk': 'low'}, {'disk': 'low'}, {}, {'disk': 'low'}]:
                with patch.dict(check.__globals__, check=lambda: ([], warnings)):
                    check.__globals__['main']()
            self.assertEqual(send.call_count, 2)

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

    def test_resume_reports_link_and_timeout_without_forcing_sleep(self):
        resume = check.__globals__['resume_check']
        link = self.root / 'sys/class/net/wlan0'
        (link / 'wireless').mkdir(parents=True)
        self.write('sys/class/net/wlan0/operstate', 'up')
        with patch('time.clock_gettime', side_effect=[1, 10]), patch('time.monotonic', return_value=1), \
             patch('builtins.print') as output:
            resume(self.root)
            self.assertIn('Wi-Fi', output.call_args.args[0])
        with patch('time.clock_gettime', return_value=0), patch('time.monotonic', side_effect=[0, 0, 0, 181]), \
             patch('builtins.print'), self.assertRaises(SystemExit):
            resume(self.root)

    def test_battery_service_uses_packaged_notifier(self):
        shell = ROOT / 'desktop/shell'
        service = (shell / 'shell/plugins/services/battery/Service.qml').read_text()
        self.assertNotIn('"omarchy-battery-low"', service)
        self.assertIn('"omarchy-notification-send", "-u", "critical"', service)
        self.assertTrue((shell / 'bin/omarchy-notification-send').is_file())
