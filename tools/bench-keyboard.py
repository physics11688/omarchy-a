"""Measure local cold-start command latency with the keyboard test double."""
import argparse
import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tests'))
import test_keyboard_policy as keyboard


def trial():
    fixture = keyboard.ReplacedKeyboardTests('test_hide_show_and_toggle_reach_it')
    try:
        fixture.setUp()
        start = time.monotonic()
        fixture.keyboard('show')
        while not fixture.shown():
            if time.monotonic() - start > 3:
                raise TimeoutError('No visibility acknowledgement')
            time.sleep(0.0005)
        return 1000 * (time.monotonic() - start)
    finally:
        fixture.doCleanups()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runs', type=int, default=20)
    parser.add_argument('--binary', type=Path, help='Use an existing omarchy-keyboard instead of compiling')
    args = parser.parse_args()
    if args.runs < 2:
        parser.error('Need at least two runs')
    if args.binary:
        binary = args.binary.resolve(strict=True)
        keyboard.compiled_binary = lambda: binary
    keyboard.compiled_binary()
    samples = [trial() for _ in range(args.runs)]
    print(f'cold show / fake wvkbd, n={len(samples)}: median={statistics.median(samples):.2f} ms, '
          f'p95={statistics.quantiles(samples, n=100, method="inclusive")[94]:.2f} ms')
