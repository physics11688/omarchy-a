"""The shell's launcher and restart: dead Quickshell instances leave no
runtime directories behind, and a hung shell does not stop a restart."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
LAUNCHER = ROOT / 'desktop/shell/bin/omarchy-launch-shell'
RESTART = ROOT / 'desktop/shell/bin/omarchy-restart-shell'


def function_text(script, name):
    lines = script.read_text(encoding='utf-8').splitlines()
    start = lines.index(f'{name}() {{')
    end = lines.index('}', start)
    return '\n'.join(lines[start:end + 1])


@unittest.skipUnless(shutil.which('bash'), 'the launcher is bash')
class DeadInstances(unittest.TestCase):
    def setUp(self):
        self.runtime = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.runtime)
        self.base = self.runtime / 'quickshell'
        (self.base / 'by-pid').mkdir(parents=True)
        (self.base / 'by-id').mkdir()

    def instance(self, name, pid=None, age=120):
        path = self.base / 'by-id' / name
        path.mkdir()
        (path / 'log.qslog').write_bytes(b'x' * 16)
        then = time.time() - age
        os.utime(path, (then, then))
        if pid is not None:
            (self.base / 'by-pid' / str(pid)).symlink_to(path)
        return path

    def prune(self):
        script = function_text(LAUNCHER, 'prune_dead_instances') + '\nprune_dead_instances\n'
        subprocess.run(['bash', '-c', script], check=True,
                       env=dict(os.environ, XDG_RUNTIME_DIR=str(self.runtime)))

    def test_only_the_directories_of_live_instances_and_new_ones_stay(self):
        dead_pid = 2 ** 22 + 12345  # above any pid_max: never a live process
        live = self.instance('live', pid=os.getpid())
        dead = self.instance('dead', pid=dead_pid)
        unlinked = self.instance('unlinked')
        starting = self.instance('starting', age=0)
        self.prune()
        self.assertTrue(live.exists())
        self.assertTrue(starting.exists())
        self.assertFalse(dead.exists())
        self.assertFalse(unlinked.exists())
        self.assertFalse((self.base / 'by-pid' / str(dead_pid)).is_symlink())
        self.assertTrue((self.base / 'by-pid' / str(os.getpid())).is_symlink())

    def test_no_runtime_directory_yet_is_fine(self):
        shutil.rmtree(self.base)
        self.prune()
        self.assertFalse(self.base.exists())

    def test_the_shell_starts_after_the_prune_without_detailed_logs(self):
        text = LAUNCHER.read_text(encoding='utf-8')
        start = text.index('quickshell -n --no-detailed-logs -p')
        self.assertLess(text.index('  prune_dead_instances\n'), start)


@unittest.skipUnless(shutil.which('bash'), 'the launcher is bash')
class DeviceLost(unittest.TestCase):
    """A shell that lost its GPU is killed, so the launcher starts a new one."""

    def setUp(self):
        self.runtime = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.runtime)
        self.log = self.runtime / 'omarchy-shell.log'
        # an older shell's loss, before this one started: not this shell's
        self.log.write_text('MESA: error: pvr: device lost: job=render\n')
        bin_dir = self.runtime / 'bin'
        bin_dir.mkdir()
        (bin_dir / 'logger').write_text('#!/bin/sh\nexit 0\n')
        (bin_dir / 'logger').chmod(0o755)
        self.shell = subprocess.Popen(['sleep', '60'])
        self.addCleanup(self.shell.wait, timeout=5)
        self.addCleanup(self.shell.kill)
        script = (f'log={self.log}\n' + function_text(LAUNCHER, 'watch_device_loss') +
                  f'\nwatch_device_loss {self.shell.pid} {self.log.stat().st_size}\n')
        self.watcher = subprocess.Popen(
            ['bash', '-c', script],
            env=dict(os.environ, PATH=f'{bin_dir}:{os.environ.get("PATH", "/usr/bin:/bin")}'))
        self.addCleanup(self.watcher.wait, timeout=5)
        self.addCleanup(self.watcher.kill)

    def append(self, text):
        with self.log.open('a') as f:
            f.write(text)

    def test_a_reported_loss_kills_the_shell(self):
        time.sleep(2.5)
        self.assertIsNone(self.shell.poll())  # the loss already in the log is not this shell's
        self.append('  WARN: something else\nMESA: error: ZINK: vkQueueSubmit failed (VK_ERROR_DEVICE_LOST)\n')
        self.assertEqual(self.shell.wait(timeout=8), -9)
        self.assertEqual(self.watcher.wait(timeout=5), 0)

    def test_other_output_leaves_it_and_the_watch_ends_with_the_shell(self):
        self.append('  WARN: Binding loop detected\n')
        time.sleep(4.5)
        self.assertIsNone(self.shell.poll())
        self.shell.terminate()
        self.shell.wait(timeout=5)
        self.assertEqual(self.watcher.wait(timeout=12), 0)

    def test_the_launcher_watches_each_shell_it_starts(self):
        text = LAUNCHER.read_text(encoding='utf-8')
        start = text.index('shell_pid=$!\n')
        self.assertLess(start, text.index('watch_device_loss "$shell_pid" "$log_start" &', start))


class HungShell(unittest.TestCase):
    def test_a_shell_that_outlives_the_launchers_term_is_killed(self):
        text = RESTART.read_text(encoding='utf-8')
        usr1 = text.index('kill -USR1 "$launcher"')
        kill = text.index('kill -KILL "$old"', usr1)
        self.assertLess(kill, text.index('wait_ready\n  exit', usr1))


class WatchBoundary(unittest.TestCase):
    """The watcher on a real log and process: INITIAL is there when it starts,
    whose first 4 bytes are an earlier shell's."""
    def check_log(self, initial, chunks, expected):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / 'log'
            log.write_text(initial)
            shell = subprocess.Popen(['sleep', '30'])
            script = function_text(LAUNCHER, 'watch_device_loss') + '\nlogger() { :; }\nlog=$1\nwatch_device_loss "$2" 4\n'
            watcher = subprocess.Popen(['bash', '-c', script, '_', str(log), str(shell.pid)])
            try:
                for chunk in chunks:
                    time.sleep(0.3)
                    with log.open('a') as f:
                        f.write(chunk)
                if expected:
                    self.assertEqual(shell.wait(timeout=5), -9)
                else:
                    time.sleep(1)
                    self.assertIsNone(shell.poll())
            finally:
                shell.kill()
                shell.wait()
                self.assertEqual(watcher.wait(timeout=12), 0)

    def test_before_it_watches(self):
        self.check_log('old\ndevice lost\n', [], True)

    def test_split_message(self):
        self.check_log('old\n', ['VK_ERROR_', 'DEVICE_', 'LOST\n'], True)

    def test_never_join_previous_instance(self):
        self.check_log('devi', ['ce lost\n'], False)

    def test_waiting_starts_no_programs(self):
        body = function_text(LAUNCHER, 'watch_device_loss')
        self.assertNotIn('sleep', body)
        self.assertNotIn('while kill', body)


class ShellLog(unittest.TestCase):
    def trim(self, data, prefix=''):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / 'shell log'
            log.write_bytes(data)
            script = prefix + function_text(LAUNCHER, 'trim_shell_log') + '\ntrim_shell_log'
            subprocess.run(['bash', '-c', script], env=dict(os.environ, log=str(log)),
                           check=True, timeout=3)
            self.assertEqual(list(Path(tmp).iterdir()), [log])
            return log.read_bytes()

    def test_compositor_restart_leaves_recent_diagnostics_to_the_launcher(self):
        start = ROOT / 'desktop/shell/default/labwc/autostart'
        self.assertNotIn(': > "$XDG_RUNTIME_DIR/omarchy-shell.log"', start.read_text())
        text = LAUNCHER.read_text()
        self.assertLess(text.index('  trim_shell_log\n'), text.index('  log_start='))

    def test_small_log_stays_intact(self):
        self.assertEqual(self.trim(b'x' * 1048576), b'x' * 1048576)

    def test_only_recent_diagnostics_stay(self):
        data = b'x' * 1048576 + b'last error'
        self.assertEqual(self.trim(data), data[-262144:])

    def test_failed_copy_preserves_original(self):
        data = b'x' * 1048577
        self.assertEqual(self.trim(data, 'tail() { return 1; }\n'), data)


if __name__ == "__main__":
    unittest.main()
