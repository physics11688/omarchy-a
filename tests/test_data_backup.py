"""omarchy-data: a home directory saved from one install and put back on another."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

COMMAND = Path(__file__).resolve().parents[1] / 'desktop/shell/bin/omarchy-data'


@unittest.skipUnless(shutil.which('zstd') and shutil.which('bash'), 'needs zstd')
class DataBackup(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.bin = self.tmp / 'bin'
        self.old, self.new = self.tmp / 'old home', self.tmp / 'new home'
        for directory in (self.bin, self.old, self.new):
            directory.mkdir()
        self.program('pacman', 'case $* in -Qqe) printf "base\\nkate\\nmy-aur\\n";; -Qq) printf "base\\n";; -Slq) printf "base\\nkate\\n";; *) echo "pacman $*" >> "$LOG";; esac')
        self.program('sudo', '"$@"')
        self.program('flatpak', 'case $1 in list) printf "system\\tflathub\\torg.example.App\\n";; info) exit 1;; *) echo "flatpak $*" >> "$LOG";; esac')

    def program(self, name, body):
        (self.bin / name).write_text('#!/bin/bash\n' + body + '\n')
        (self.bin / name).chmod(0o755)

    def run_in(self, home, *args, status=0, **options):
        env = {'HOME': str(home), 'PATH': f'{self.bin}:{os.environ["PATH"]}', 'LOG': str(self.tmp / 'log'), 'XDG_RUNTIME_DIR': str(self.tmp)}
        ran = subprocess.run([COMMAND, *args], env=env, capture_output=True, timeout=60, **options)
        self.assertEqual(ran.returncode, status, ran.stderr.decode())
        return ran

    def put(self, home, path, text, mode=0o644):
        file = home / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        file.chmod(mode)

    def fill(self):
        self.put(self.old, '写真/夏 1.txt', 'photo')
        self.put(self.old, '.config/app/settings', 'mine')
        self.put(self.old, '.ssh/id_ed25519', 'key', 0o600)
        self.put(self.old, '.ssh/authorized_keys', 'old computer')
        self.put(self.old, '.cache/big', 'x')
        self.put(self.old, 'Documents/.cache/kept', 'not the cache')
        self.put(self.old, '.local/share/flatpak/repo', 'x')
        (self.old / 'link').symlink_to('写真')

    def test_files_and_settings_move_to_a_new_install_over_a_pipe(self):
        self.fill()
        self.put(self.new, '.config/app/settings', 'default')
        self.put(self.new, '.config/other', 'stays')
        self.put(self.new, '.ssh/authorized_keys', 'this computer')
        archive = self.run_in(self.old, 'backup', '-').stdout
        self.run_in(self.new, 'restore', '-', input=archive)
        self.assertEqual((self.new / '写真/夏 1.txt').read_text(), 'photo')
        self.assertEqual((self.new / '.config/app/settings').read_text(), 'mine')
        self.assertEqual((self.new / '.config/other').read_text(), 'stays')
        self.assertEqual((self.new / '.ssh/id_ed25519').stat().st_mode & 0o777, 0o600)
        self.assertEqual(os.readlink(self.new / 'link'), '写真')
        self.assertTrue((self.new / 'Documents/.cache/kept').is_file())
        # The access of the computer that does the move is not taken away.
        self.assertEqual((self.new / '.ssh/authorized_keys').read_text(), 'this computer')
        self.assertFalse((self.new / '.cache').exists())
        self.assertFalse((self.new / '.local/share/flatpak').exists())
        self.assertEqual(list(self.new.glob('.omarchy-restore.*')), [])
        # What it replaced can be had back.
        kept, = (self.new / '.local/state/omarchy').glob('before-restore-*.tar.zst')
        text = subprocess.run(f'zstd -dcq "{kept}" | tar -xO ./.config/app/settings', shell=True, capture_output=True, text=True).stdout
        self.assertEqual(text, 'default')

    def test_a_cut_off_or_foreign_backup_changes_nothing(self):
        self.fill()
        self.put(self.old, 'random', os.urandom(200000).hex())
        self.put(self.new, '.config/app/settings', 'default')
        archive = self.run_in(self.old, 'backup', '-').stdout
        before = sorted(self.new.rglob('*'))
        for broken in (archive[:len(archive) // 2], b'', archive[:-3]):
            self.run_in(self.new, 'restore', '-', input=broken, status=1)
            self.assertEqual((self.new / '.config/app/settings').read_text(), 'default')
            self.assertEqual(sorted(self.new.rglob('*')), before)
        foreign = subprocess.run(['tar', '-C', self.old, '-cf', '-', '--zstd', '.config'], capture_output=True, check=True).stdout
        self.run_in(self.new, 'restore', '-', input=foreign, status=1)
        self.assertEqual(sorted(self.new.rglob('*')), before)

    def test_a_backup_in_the_home_directory_leaves_itself_out(self):
        self.fill()
        target = self.old / 'backup.tar.zst'
        self.run_in(self.old, 'backup', str(target))
        self.assertEqual(target.stat().st_mode & 0o777, 0o600)
        names = subprocess.run(['tar', '--zstd', '-tf', target], capture_output=True, text=True, check=True).stdout
        self.assertNotIn('backup.tar.zst', names)
        self.run_in(self.old, 'backup', str(target), status=1)

    @unittest.skipUnless(shutil.which('gpg'), 'needs gpg')
    def test_an_encrypted_backup_opens_with_its_passphrase_only(self):
        self.fill()
        target = self.old / 'saved.tar.zst.gpg'

        def run(home, *args, words, status=0):
            read, write = os.pipe()
            os.write(write, words.encode() + b'\n')
            os.close(write)
            env = {'HOME': str(home), 'PATH': f'{self.bin}:{os.environ["PATH"]}', 'LOG': str(self.tmp / 'log'),
                   'XDG_RUNTIME_DIR': str(self.tmp), 'OMARCHY_DATA_PASSPHRASE_FD': str(read)}
            ran = subprocess.run([COMMAND, *args], env=env, capture_output=True, timeout=60, pass_fds=[read])
            os.close(read)
            self.assertEqual(ran.returncode, status, ran.stderr.decode())

        run(self.old, 'backup', str(target), words='short', status=1)
        self.assertFalse(target.exists())
        run(self.old, 'backup', str(target), words='正しい horse battery')
        self.assertNotIn(b'photo', target.read_bytes())
        self.assertFalse((self.old / '.gnupg').exists())
        before = sorted(self.new.rglob('*'))
        run(self.new, 'restore', str(target), words='wrong horse battery', status=1)
        self.assertEqual(sorted(self.new.rglob('*')), before)
        data = bytearray(target.read_bytes())
        data[len(data) // 2] ^= 1
        damaged = self.tmp / 'damaged.tar.zst.gpg'
        damaged.write_bytes(data)
        run(self.new, 'restore', str(damaged), words='正しい horse battery', status=1)
        self.assertEqual(sorted(self.new.rglob('*')), before)
        run(self.new, 'restore', str(target), words='正しい horse battery')
        self.assertEqual((self.new / '写真/夏 1.txt').read_text(), 'photo')

    def test_apps_installs_what_is_missing_and_names_the_rest(self):
        archive = self.run_in(self.old, 'backup', '-').stdout
        self.run_in(self.new, 'restore', '-', input=archive)
        text = COMMAND.read_text().replace('/dev/tty', '/dev/null')
        copy = self.tmp / 'omarchy-data'
        copy.write_text(text)
        copy.chmod(0o755)
        env = {'HOME': str(self.new), 'PATH': f'{self.bin}:{os.environ["PATH"]}', 'LOG': str(self.tmp / 'log')}
        ran = subprocess.run([copy, 'apps'], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertEqual((self.tmp / 'log').read_text(), 'pacman -S --needed -- kate\nflatpak install --system flathub org.example.App\n')
        self.assertIn('my-aur', ran.stderr)


if __name__ == '__main__':
    unittest.main()
