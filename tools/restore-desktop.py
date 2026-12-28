"""On the tablet, inspect or explicitly restore the saved desktop package only."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess


def verify(directory):
    receipt = json.loads((directory / 'package.json').read_text(encoding='utf-8'))
    name = receipt['file']
    if (Path(name).name != name or not name.startswith('omarchy-a-')
            or not name.endswith('-aarch64.pkg.tar.zst')
            or receipt['name'] != 'omarchy-a' or receipt['architecture'] != 'aarch64'):
        raise ValueError('Unexpected package or architecture')
    package = directory / name
    if package.is_symlink() or package.stat().st_size != receipt['bytes']:
        raise ValueError('Unexpected file or size')
    digest = hashlib.sha256()
    with package.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            digest.update(chunk)
    if digest.hexdigest() != receipt['sha256']:
        raise ValueError('SHA-256 mismatch')
    return package


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--restore', action='store_true')
    args = parser.parse_args()
    package = verify(args.directory.resolve())
    print('Verified file:', package, flush=True)
    if not args.restore:
        return
    print('Installed:', subprocess.check_output(['pacman', '-Q', 'omarchy-a'], text=True).strip())
    print('Saved:', subprocess.check_output(['pacman', '-Qp', str(package)], text=True).strip())
    if input('Restore desktop package only? Type RESTORE: ') == 'RESTORE':
        subprocess.run(['sudo', 'pacman', '-U', str(package)], check=True)


if __name__ == '__main__':
    main()
