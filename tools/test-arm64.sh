#!/bin/bash
# Run from a Linux host with qemu-user and aarch64-linux-gnu-gcc + static libc.
# Or: CC="zig cc -target aarch64-linux-musl" bash tools/test-arm64.sh
# These are isolated policy tests. No root, tablet or system services needed.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
read -ra cc <<< "${CC:-aarch64-linux-gnu-gcc}"
qemu=$(command -v "${QEMU:-qemu-aarch64}") || { echo 'Need qemu-aarch64' >&2; exit 1; }
for name in powerd keyboard; do
  "${cc[@]}" -static -std=c99 -O1 "desktop/configuration/$name.c" -pthread -lm -o "$tmp/$name"
  printf '#!/bin/bash\nexec %q %q "$@"\n' "$qemu" "$tmp/$name" > "$tmp/run-$name"
  chmod +x "$tmp/run-$name"
done
timeout 180s python3 - "$tmp" <<'PY'
from pathlib import Path
import sys
import unittest

sys.path.insert(0, 'tests')
import test_powerd as power
import test_keyboard_policy as keyboard

root = Path(sys.argv[1])
power.compiled_binary = lambda: root / 'run-powerd'
keyboard.compiled_binary = lambda: root / 'run-keyboard'
classes = [power.SupplyEvents, power.Scenarios, power.IdleGrace, power.Exhaustive,
           power.SmartCover, power.InputEventRecords, power.Buttons, power.Brightness,
           keyboard.KeyboardPolicyTests]
suite = unittest.TestSuite(unittest.defaultTestLoader.loadTestsFromTestCase(c) for c in classes)
result = unittest.TextTestRunner().run(suite)
if not result.wasSuccessful() or not result.testsRun:
    sys.exit(1)
PY
