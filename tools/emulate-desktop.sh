#!/bin/bash
# 公式の ARM64 イメージにこのチェックアウトのデスクトップを重ね、QEMU で起動して画面を PNG に保存する。
# iPad は不要。x86_64 か ARM64 の Linux（WSL2 を含む）で root として実行する:
#   sudo tools/emulate-desktop.sh [保存先（既定 out/emulator）]
# 必要なもの: qemu-user-static curl zstd rsync gcc-aarch64-linux-gnu、空き容量 約8 GB。
# 確かめられるのは画面とプログラムだけ。iPad のカーネル、GPU、タッチ、USB、スリープは対象外。
#
# WORK (cache, default ~/.cache/omarchy-a-emulator), MODE (2160x1620), SCALE (2)
# and CAPACITY (73, the battery) change the run. OFFICIAL=1 leaves the image as
# released. IDLE=60 also counts, for that many seconds at rest on the home
# screen, the programs started and the processor time used: compare two trees
# with it. How smooth a tablet is cannot be measured here: that is its GPU's.
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
releases=https://github.com/OrchardLinux/omarchy-a/releases
work=${WORK:-$HOME/.cache/omarchy-a-emulator}
omarchy=/usr/share/omarchy

# Everything below the second start runs in namespaces of its own: its mounts
# and processes are gone when it ends, however it ends.
if [[ ${1:-} != --inside ]]; then
  output=${1:-$project/out/emulator}
  (( EUID == 0 )) || { echo 'root で実行してください（sudo）。' >&2; exit 1; }
  for tool in curl zstd rsync python3 unshare; do
    command -v "$tool" >/dev/null || { echo "$tool が必要です。" >&2; exit 1; }
  done
  mkdir -p "$work" "$output"
  curl -fsSL -o "$work/index.toml" "$releases/latest/download/index.toml"
  curl -fsSL -o "$work/release.toml" "$releases/latest/download/release.toml"
  # The release's own checksums decide what is taken.
  readarray -t release < <(python3 - "$work" <<'PY'
import hashlib, sys, tomllib
from pathlib import Path
work = Path(sys.argv[1])
index = tomllib.loads((work / 'index.toml').read_text())['release']
manifest = (work / 'release.toml').read_bytes()
if hashlib.sha256(manifest).hexdigest() != index['sha256']:
    sys.exit('release.toml does not match its index')
root = tomllib.loads(manifest.decode())['root']
print(root['url'], root['sha256'], root['map']['url'], sep='\n')
PY
  )
  (( ${#release[@]} == 3 )) || exit 1
  image=$work/${release[1]}.img
  if [[ ! -f $image ]]; then
    echo '公式イメージをダウンロードします（約1.2 GB）'
    curl -fL --retry 3 -C - -o "$work/${release[1]}.zst" "${release[0]}"
    if ! printf '%s  %s\n' "${release[1]}" "$work/${release[1]}.zst" | sha256sum -c --quiet; then
      rm -f "$work/${release[1]}.zst"
      echo 'チェックサムが一致しません。もう一度実行してください。' >&2
      exit 1
    fi
    zstd -dqf --sparse "$work/${release[1]}.zst" -o "$image.new"
    # The file ends with the last block in use, the file system does not.
    truncate -s "$(curl -fsSL "${release[2]}" | python3 -c 'import json, sys; m = json.load(sys.stdin); print(m["blocks"] * m["block_size"])')" "$image.new"
    mv "$image.new" "$image"
    rm -f "$work/${release[1]}.zst"
  fi
  exec unshare --mount --pid --fork --mount-proc --kill-child "$0" --inside "$image" "$output" "${SUDO_UID:-0}:${SUDO_GID:-0}"
fi

image=$2 output=$3 owner=$4
mount --make-rprivate /
mount -t tmpfs emulator /mnt
mkdir -p /mnt/official /mnt/changes /mnt/root
mount -o loop,ro,noload "$image" /mnt/official
# The image itself is never written to.
mkdir /mnt/changes/upper /mnt/changes/work
mount -t overlay overlay -o lowerdir=/mnt/official,upperdir=/mnt/changes/upper,workdir=/mnt/changes/work /mnt/root
root=/mnt/root

if [[ $(uname -m) != aarch64 ]]; then
  [[ -e /proc/sys/fs/binfmt_misc/register ]] || mount -t binfmt_misc none /proc/sys/fs/binfmt_misc
  if ! chroot "$root" /usr/bin/true 2>/dev/null; then
    qemu=$(command -v qemu-aarch64-static) || { echo 'qemu-user-static が必要です。' >&2; exit 1; }
    # F: the kernel keeps the interpreter open, so the image needs no copy of it.
    printf ':omarchy-aarch64:M::\\x7fELF\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\xb7\\x00:\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\x00\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xfe\\xff\\xff\\xff:%s:OCF' "$qemu" \
      > /proc/sys/fs/binfmt_misc/register
  fi
fi
chroot "$root" /usr/bin/true || { echo 'ARM64 のプログラムを実行できません。' >&2; exit 1; }

if [[ -z ${OFFICIAL:-} ]]; then
# This checkout's desktop over the image's, as desktop/install-tree lays it out.
for part in bin default shell; do
  rsync -a --exclude='*.orig' "$project/desktop/shell/$part/" "$root$omarchy/$part/"
done
rsync -a "$project/desktop/icons/" "$root$omarchy/icons/"
"$project/desktop/pop-tiles" "$root$omarchy/icons"
# The translations come with upstream Omarchy, at the image's own commit.
i18n=$root$omarchy/default/i18n/ja
for file in shell menu keybindings; do
  url=https://raw.githubusercontent.com/basecamp/omarchy/$(<"$root$omarchy/UPSTREAM_COMMIT")/default/i18n/ja/$file.json
  curl -fsSL "$url" -o "$work/$file.json"
  python3 - "$work/$file.json" "$project/desktop/shell/default/i18n/ja/$file.json" "$i18n/$file.json" <<'PY'
import json, sys
from pathlib import Path
texts = json.loads(Path(sys.argv[1]).read_text())
if Path(sys.argv[2]).exists():
    texts.update(json.loads(Path(sys.argv[2]).read_text()))
Path(sys.argv[3]).write_text(json.dumps(texts, ensure_ascii=False))
PY
done
install -D -m 644 "$project/desktop/configuration/language" "$root/etc/skel/.config/omarchy/language"
find "$root$omarchy/shell" -name '*.qml' -exec sed -i -E 's/^(import QtQuick)( as .*)?$/\1 6.11\2/' {} +
rsync -a "$project/system/overlay/usr/share/" "$root/usr/share/"
chmod 755 "$root$omarchy"/bin/*
for program in "$root$omarchy"/bin/*; do ln -sf "$omarchy/bin/${program##*/}" "$root/usr/bin/"; done
cc=aarch64-linux-gnu-gcc
[[ $(uname -m) != aarch64 ]] || cc=gcc
if command -v "$cc" >/dev/null; then
  "$cc" -static -O2 -w "$project/desktop/configuration/keyboard.c" -pthread -lm -o "$root$omarchy/bin/omarchy-keyboard"
  "$cc" -static -O2 -w "$project/desktop/configuration/powerctl.c" -o "$root/usr/libexec/omarchy-powerctl"
else
  echo "$cc がないため、C のプログラムは公式版のままです。"
fi
fi
# What a new user starts with, also where the image made the user already.
mkdir -p "$root/home/tablet"
rsync -a --ignore-existing "$root/etc/skel/" "$root/home/tablet/"
chown -R 1000:1000 "$root/home/tablet"

mount -t proc proc "$root/proc"
mount --rbind /dev "$root/dev"
mount --make-rslave "$root/dev"
for dir in dev/shm run tmp sys; do mount -t tmpfs -o mode=1777 tmpfs "$root/$dir"; done
install -d -m 700 -o 1000 -g 1000 "$root/run/user/1000"
battery=$root/sys/class/power_supply/BAT0
mkdir -p "$battery"
echo Battery > "$battery/type"; echo 1 > "$battery/present"
echo "${CAPACITY:-73}" > "$battery/capacity"; echo Discharging > "$battery/status"

session() {
  chroot "$root" /usr/bin/setpriv --reuid=1000 --regid=1000 --clear-groups /usr/bin/env -i \
    HOME=/home/tablet USER=tablet LANG=C.UTF-8 "PATH=/usr/bin:$omarchy/bin" OMARCHY_PATH=$omarchy \
    XDG_RUNTIME_DIR=/run/user/1000 XDG_CURRENT_DESKTOP=labwc XDG_SESSION_TYPE=wayland OMARCHY_TOUCH_MODE=1 \
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 LABWC_UPDATE_ACTIVATION_ENV=0 \
    LIBGL_ALWAYS_SOFTWARE=1 QT_QUICK_BACKEND=software QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=qtengine "$@"
}
# shellcheck disable=SC2016
session dbus-run-session bash -c '
  echo "$DBUS_SESSION_BUS_ADDRESS" > "$XDG_RUNTIME_DIR/bus-address"
  /usr/libexec/arch-ipad-first-theme
  export XDG_CONFIG_DIRS="$HOME/.local/state/omarchy/xdg-config:/etc/xdg"
  exec labwc -m' > "$output/labwc.log" 2>&1 &
app() {
  local bus
  # Not $(<file): bash ends the whole script when that file is missing.
  bus=$(cat "$root/run/user/1000/bus-address") || return 1
  session WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS="$bus" timeout 60 "$@"
}
ipc() { app qs ipc -p "$omarchy/shell" call "$@" >/dev/null; }
# until SECONDS COMMAND...: waits for it to succeed.
until_ok() { local end=$((SECONDS + $1)); shift; until "$@" >/dev/null 2>&1; do (( SECONDS < end )) || return 1; sleep 1; done; }
shot() { sleep "$2"; app grim -c "/tmp/$1.png"; cp "$root/tmp/$1.png" "$output/"; echo "  $output/$1.png"; }
finish() {
  status=$?
  cp "$root/run/user/1000/omarchy-shell.log" "$output/" 2>/dev/null || true
  chown -R "$owner" "$output" 2>/dev/null || true
  (( status == 0 )) || echo "失敗しました。$output のログを確認してください。" >&2
}
trap finish EXIT

echo 'デスクトップを起動しています（数分かかることがあります）'
until_ok 90 app wlr-randr
app wlr-randr --output HEADLESS-1 --custom-mode "${MODE:-2160x1620}" --scale "${SCALE:-2}"
until_ok 180 ipc shell ping
until_ok 120 test -s "$root/run/user/1000/omarchy-desktop-ready.json"
ipc omarchy.home goHome; shot home 12
if [[ -n ${IDLE:-} ]]; then
  # What runs at start-up is not the resting load.
  sleep 60
  load() { awk '/^processes/ { print $2 }' /proc/stat; cat /proc/[0-9]*/stat 2>/dev/null | awk '{ sub(/^.*\) /, ""); t += $12 + $13 + $14 + $15 } END { print t }'; }
  readarray -t before < <(load); sleep "$IDLE"; readarray -t after < <(load)
  hz=$(getconf CLK_TCK)
  echo "待機 $IDLE 秒: 起動したプログラム $((after[0] - before[0])) 個、CPU $(( (after[1] - before[1]) * 1000 / hz )) ms" | tee "$output/idle.txt"
fi
app omarchy-notification-send -u critical -t 0 "Battery ${CAPACITY:-73}%" 'Emulator test'; shot notification 6
ipc notifications dismissAll
ipc omarchy.settings open update; shot settings 15; ipc omarchy.settings close
# omarchy-keyboard finds its keyboard by /proc/PID/exe, which is QEMU here:
# ask the keyboard itself, with the signal that omarchy-keyboard sends.
keyboard=$(pgrep -of wvkbd-mobintl) && kill -USR2 "$keyboard" && shot keyboard 6 && kill -USR1 "$keyboard"
ipc lock preview; shot lock 10
[[ -n ${OFFICIAL:-} ]] || app omarchy-tablet-health > "$output/health.txt"
if grep -E 'ReferenceError|TypeError|SyntaxError|is not a type|Failed to load|failed to start.*omarchy-' "$root/run/user/1000/omarchy-shell.log"; then
  echo 'シェルのログに QML かコマンド起動のエラーがあります。' >&2
  exit 1
fi
echo 'エミュレーターでの確認が終わりました。'
