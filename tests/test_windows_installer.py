"""tools/windows: the installer that runs Orchard in WSL2, against stand-ins for
wsl.exe, usbipd.exe and winget.exe. The runs need PowerShell (pwsh)."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading
import unittest

WINDOWS = Path(__file__).resolve().parents[1] / 'tools/windows'
PWSH = shutil.which('pwsh')
BOM = b'\xef\xbb\xbf'

WSL = r'''#!/bin/bash
echo "wsl $*" >> "$T/calls"
case $1 in
  --version) [[ -f $T/wsl ]] || exit 1; echo "WSL バージョン: $(<"$T/wsl").0" ;;
  --list) [[ $2 != --verbose || ! -f $T/distro ]] || { printf '  NAME STATE VERSION\r\n* Orchard Stopped %s\r\n' "$(cat "$T/generation" 2>/dev/null || echo 2)"; exit; }
    [[ ! -f $T/distro ]] || printf 'Ubuntu\r\nOrchard\r\n' ;;
  --install) [[ ! -f $T/no-virtualisation ]] || exit 1; touch "$T/distro" ;;
  --set-version) echo "$3" > "$T/generation" ;;
  --distribution)
    # wsl.exe ... --exec /bin/bash -c SCRIPT, with /root and the network elsewhere.
    script=${*: -1}
    HOME=$T PATH=$T/linux:$PATH /bin/bash -c "${script//\/root\//$T/}" ;;
esac
'''


class Files(unittest.TestCase):
    def test_encodings_are_what_windows_reads(self):
        # Windows PowerShell 5.1 reads a file without a mark in the old code page.
        for file in WINDOWS.glob('*.ps1'):
            data = file.read_bytes()
            self.assertTrue(data.isascii() or data.startswith(BOM), file.name)
        # `irm | iex` runs the text itself, where a mark is a syntax error.
        self.assertTrue((WINDOWS / 'install.ps1').read_bytes().isascii())

    def test_the_bootstrap_fetches_files_that_exist(self):
        text = (WINDOWS / 'install.ps1').read_text()
        names = re.findall(r"'([\w-]+\.(?:ps1|cmd))'", text)
        self.assertIn('Install-Orchard.ps1', names)
        for name in names:
            self.assertTrue((WINDOWS / name).is_file(), name)

    def test_the_window_opens_under_windows_default_policy(self):
        self.assertIn(b'-ExecutionPolicy Bypass', (WINDOWS / 'Orchard.cmd').read_bytes())
        self.assertIn("'-ExecutionPolicy','Bypass'", (WINDOWS / 'Orchard-Desktop.ps1').read_text(encoding='utf-8-sig'))


@unittest.skipUnless(PWSH, 'needs PowerShell')
class Installer(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.program('bin/wsl.exe', WSL)
        self.program('bin/winget.exe', '#!/bin/bash\necho "winget $*" >> "$T/calls"\necho 5.3.0 > "$T/usbipd"\n'
                     'cp "$T/usbipd.exe" "$T/bin/usbipd.exe"\n')
        self.program('usbipd.exe', '#!/bin/bash\n[[ $1 != --version ]] || echo "$(<"$T/usbipd")+12.Branch.master"\n'
                     'if [[ $1 = list && -s $T/unplugged ]]; then sed -i 1d "$T/unplugged"; echo Connected:; exit; fi\n'
                     '[[ $1 != list ]] || printf "Connected:\\n1-4    05ac:12ab  Apple Mobile Device  Not shared\\n"\n')
        self.program('linux/curl', '#!/bin/bash\nwhile (( $# )); do [[ $1 != -o ]] || out=$2; shift; done\n'
                     'echo "echo tools-install \\$* >> $T/calls" > "$out"\n')
        self.program('linux/modprobe', '#!/bin/bash\n')
        self.program('linux/ssh-keygen', '#!/bin/bash\n')
        self.program('linux/wslpath', '#!/bin/bash\necho "$2"\n')
        self.program('linux/orchard', '#!/bin/bash\nprintf "orchard" >> "$T/calls"; printf " [%s]" "$@" >> "$T/calls"; echo >> "$T/calls"\n'
                     # The device: exec runs here, in a home directory of its own.
                     'case $1 in ssh-access) touch "$T/access" ;; push) cp "${@: -2:1}" "${@: -1}" ;;\n'
                     'exec) [[ -f $T/access ]] || exit 1; while [[ $1 != -- ]]; do shift; done; shift\n'
                     '  cd /; HOME=$T/device PATH=${PATH#"$T/linux:"} "$@" ;; esac\n')
        (self.tmp / 'device').mkdir()

    def program(self, path, text):
        file = self.tmp / path
        file.parent.mkdir(exist_ok=True)
        file.write_text(text)
        file.chmod(0o755)

    def run_installer(self, *args, answer='INSTALL\n', script=WINDOWS / 'Install-Orchard.ps1', **extra):
        env = dict({**os.environ, 'OMARCHY_WIFI_NAME': '', 'OMARCHY_WIFI_KEY': '', **extra}, T=str(self.tmp), PATH=f'{self.tmp}/bin:{os.environ["PATH"]}', OS='Windows_NT',
                   DOTNET_SYSTEM_GLOBALIZATION_INVARIANT='1', POWERSHELL_TELEMETRY_OPTOUT='1')
        command = [PWSH, '-NoProfile', '-File', str(script), *args]
        if isinstance(answer, str):
            ran = subprocess.run(command, env=env, input=answer, capture_output=True, text=True, timeout=90)
        else:
            ran = self.converse(command, env, answer)
        calls = self.tmp / 'calls'
        return ran, calls.read_text() if calls.exists() else ''

    def converse(self, command, env, answers):
        """Each (prompt, answer) given once its prompt shows, as a person does:
        PowerShell's Read-Host takes all the input there is, and what runs after
        it would get none."""
        process = subprocess.Popen(command, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.addCleanup(process.stdout.close)
        stop = threading.Timer(90, process.kill)
        stop.start()
        output, seen = b'', 0
        try:
            for prompt, answer in answers:
                while (at := output.find(prompt.encode(), seen)) < 0:
                    chunk = os.read(process.stdout.fileno(), 65536)
                    if not chunk:
                        break
                    output += chunk
                if at < 0:
                    break
                seen = at + len(prompt.encode())
                process.stdin.write(answer.encode() + b'\n')
                process.stdin.flush()
            process.stdin.close()
            while chunk := os.read(process.stdout.fileno(), 65536):
                output += chunk
            code = process.wait()
        finally:
            stop.cancel()
        return subprocess.CompletedProcess(command, code, output.decode(errors='replace'), '')

    def test_a_new_pc_gets_everything_then_the_system(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        ran, calls = self.run_installer('-Official')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        order = ['winget install --exact --id dorssel.usbipd-win',
                 'wsl --install --distribution Ubuntu-24.04 --name Orchard --no-launch',
                 'tools-install --cli', 'orchard [setup] [usbipd]', 'orchard [install] [omarchy-a] [--channel] [stable]']
        at = [calls.find(text) for text in order]
        self.assertNotIn(-1, at, calls)
        self.assertEqual(at, sorted(at))

    def test_a_second_run_installs_nothing_again_and_starts_the_device(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        self.run_installer('-Action', 'Setup')
        (self.tmp / 'calls').unlink()
        ran, calls = self.run_installer('-Action', 'Launch')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn('orchard [launch]', calls)
        self.assertNotIn('winget', calls)
        self.assertNotIn('wsl --install', calls)

    def test_a_build_of_ones_own_is_passed_by_path(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        folder = self.tmp / "my build 日本語 $(id) 'x'"
        folder.mkdir()
        (folder / 'release.toml').write_text('')
        ran, calls = self.run_installer('-Manifest', str(folder))
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn(f'orchard [install] [{folder}/release.toml]\n', calls)

    def test_an_environment_made_as_wsl_1_is_converted(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        (self.tmp / 'generation').write_text('1')
        ran, calls = self.run_installer('-Action', 'Setup')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertLess(calls.index('wsl --set-version Orchard 2'), calls.index('orchard [setup]'))

    def test_a_trial_leaves_the_devices_storage_alone(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        ran, calls = self.run_installer('-Action', 'Trial', '-Official')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn('orchard [install] [omarchy-a] [--channel] [stable] [--disk]\n', calls)
        ran, calls = self.run_installer('-Action', 'LaunchTrial')
        self.assertIn('orchard [launch] [--disk]\n', calls)

    def test_it_waits_for_the_device_to_be_plugged_in(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        (self.tmp / 'unplugged').write_text('x\nx\nx\n')
        ran, calls = self.run_installer('-Official')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn('iPad / iPhone を待っています', ran.stdout)
        self.assertEqual((self.tmp / 'unplugged').read_text(), '')
        self.assertIn('orchard [install]', calls)

    def test_the_wifi_typed_before_is_on_the_new_system(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        (self.tmp / 'access').touch()
        self.program('linux/nmcli', '#!/bin/bash\n')
        key = 'p@ss "word" $1'
        # The command itself is tried against NetworkManager elsewhere; here, what reaches it.
        script = self.tmp / 'omarchy-wifi-add'
        script.write_text('#!/bin/bash\n{ echo "$# $1"; cat; } > "$HOME/wifi"\n')
        installer = self.tmp / 'Install-Orchard.ps1'
        shutil.copy(WINDOWS / 'Install-Orchard.ps1', installer)
        ran, calls = self.run_installer('-Official', script=installer, OMARCHY_WIFI_NAME='うちの Wi-Fi', OMARCHY_WIFI_KEY=key)
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn('[--channel] [stable] [--ssh]\n', calls)
        self.assertEqual((self.tmp / 'device/wifi').read_text(), f'1 -\nうちの Wi-Fi\n{key}\n')
        self.assertNotIn(key, calls)
        self.assertNotIn(key, ran.stdout)

    def test_data_moves_from_one_install_to_the_next(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        note = self.tmp / 'device/メモ.txt'
        note.write_text('大事')
        home = self.tmp / 'windows user'
        home.mkdir()
        os.environ['HOME'], old = str(home), os.environ.get('HOME', '/')
        self.addCleanup(os.environ.__setitem__, 'HOME', old)
        ran, calls = self.run_installer('-Action', 'Backup', answer='long enough 1\nlong enough 1\n')
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertIn('orchard [ssh-access]', calls)     # asked for once, then used
        saved, = (home / 'OmarchyA-Backup').iterdir()
        self.assertRegex(saved.name, r'^omarchy-\d{8}-\d{6}\.tar\.zst\.gpg$')
        note.unlink()                                      # the device is installed anew
        ran, calls = self.run_installer('-Action', 'Restore', answer='no\n')
        self.assertFalse(note.exists())
        self.assertNotIn('大事'.encode(), saved.read_bytes())
        ran, calls = self.run_installer('-Action', 'Restore', answer=[('RESTORE と入力', 'RESTORE'), ('パスフレーズ: ', 'wrong words')])
        self.assertIn('パスフレーズが違うか', ran.stdout)
        self.assertNotEqual(ran.returncode, 0)
        self.assertFalse(note.exists())
        ran, calls = self.run_installer('-Action', 'Restore', answer=[('RESTORE と入力', 'RESTORE'), ('パスフレーズ: ', 'long enough 1')])
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertEqual(note.read_text(), '大事')
        self.assertTrue(os.access(self.tmp / 'device/.local/bin/omarchy-data', os.X_OK))
        self.assertEqual(list(Path('/tmp').glob('omarchy-data.*')), [])

    def test_a_backup_cut_off_leaves_no_file_that_looks_whole(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        (self.tmp / 'access').touch()
        self.program('linux/zstd', '#!/bin/bash\n[[ $1 != -tq ]] || exit 1\nexec /usr/bin/zstd "$@"\n')
        os.environ['HOME'], old = str(self.tmp), os.environ.get('HOME', '/')
        self.addCleanup(os.environ.__setitem__, 'HOME', old)
        ran, _ = self.run_installer('-Action', 'Backup', answer='long enough 1\nlong enough 1\n')
        self.assertNotEqual(ran.returncode, 0)
        self.assertEqual(list((self.tmp / 'OmarchyA-Backup').iterdir()), [])

    def test_without_the_typed_word_the_device_is_left_alone(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        ran, calls = self.run_installer('-Official', answer='install\n')
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertNotIn('orchard [install]', calls)

    def test_check_changes_nothing(self):
        ran, calls = self.run_installer('-Action', 'Check')
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertIn('未導入', ran.stdout)
        self.assertEqual(calls, 'wsl --version\n')

    def test_a_failed_environment_says_what_to_check(self):
        (self.tmp / 'wsl').write_text('2.5.7')
        (self.tmp / 'no-virtualisation').touch()
        ran, calls = self.run_installer()
        self.assertNotEqual(ran.returncode, 0)
        self.assertIn('BIOS/UEFI', ran.stdout + ran.stderr)
        self.assertNotIn('orchard', calls)


if __name__ == '__main__':
    unittest.main()
