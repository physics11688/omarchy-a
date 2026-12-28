#!/bin/sh
# The install.sh of this fork's builds: installs Orchard's command line, then
# this build on the connected device. What is given to it goes to
# `orchard install` (--split 32, --disk, ...).
set -eu
INDEX=@INDEX@
command -v curl >/dev/null 2>&1 || { echo 'curl が必要です。' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/install.sh" https://github.com/OrchardLinux/tools/releases/latest/download/install.sh
sh "$work/install.sh" --cli
orchard=${ORCHARD_BIN:-$HOME/.local/bin}/orchard
if [ -t 0 ] || ! (: </dev/tty) 2>/dev/null; then "$orchard" install "$INDEX" "$@"; else "$orchard" install "$INDEX" "$@" </dev/tty; fi
