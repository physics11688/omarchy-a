"""The tablet's firewall, loaded into a network namespace of its own."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RULES = ROOT / 'system/overlay/usr/lib/omarchy-a/firewall.nft'
NFT = shutil.which('nft', path='/usr/sbin:/usr/bin:/sbin')

SCRIPT = r'''set -eu
ip link set lo up
ip netns add outside 2>/dev/null
trap 'ip netns del outside' EXIT
for n in 1 2; do
  name=$([ $n = 1 ] && echo wlan0 || echo usb0)
  ip link add "$name" type veth peer name far$n
  ip link set far$n netns outside
  ip addr add 10.9.$n.1/24 dev "$name"; ip link set "$name" up
  ip -n outside addr add 10.9.$n.2/24 dev far$n; ip -n outside link set far$n up
done
nft -f "$1"; nft -f "$1"
python3 - <<'PY'
import socket, subprocess
listeners = []
for port in (22, 8080, 53317):
    s = socket.create_server(('0.0.0.0', port)); listeners.append(s)
def reached(host, port):
    code = f"import socket; socket.create_connection(('{host}', {port}), 0.6)"
    return subprocess.run(['ip', 'netns', 'exec', 'outside', 'python3', '-c', code], stderr=subprocess.DEVNULL).returncode == 0
print(reached('10.9.1.1', 22), reached('10.9.1.1', 8080), reached('10.9.1.1', 53317), reached('10.9.2.1', 8080))
PY
'''


class Firewall(unittest.TestCase):
    def test_it_is_on_from_the_start_and_on_updated_tablets(self):
        self.assertIn("'omarchy-firewall.service'", (ROOT / 'release/public_root.py').read_text())
        self.assertIn('enable --now omarchy-firewall.service', (ROOT / 'system/overlay/usr/lib/omarchy-a/package-install').read_text())

    @unittest.skipUnless(NFT and shutil.which('ip') and os.geteuid() == 0, 'needs root, nft and ip')
    def test_only_ssh_the_cable_and_opened_ports_answer(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / 'mine.nft').write_text('tcp dport 53317 accept\n')
            rules = Path(tmp) / 'rules'
            rules.write_text(RULES.read_text().replace('/etc/omarchy-a/firewall.d', tmp))
            ran = subprocess.run(['unshare', '--net', '--mount', 'bash', '-c', SCRIPT, '_', rules], capture_output=True, text=True, timeout=60)
        if 'Operation not permitted' in ran.stderr:
            self.skipTest('no network namespaces here')
        self.assertEqual(ran.stdout, 'True False True True\n', ran.stderr)


if __name__ == '__main__':
    unittest.main()
