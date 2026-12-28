#!/usr/bin/env bash
# Probe the shipped remote without changing the user's Flatpak installation.
set -euo pipefail
# The flatpak package brings it on the tablet; elsewhere Flathub's own.
repo=/usr/share/flatpak/remotes.d/flathub.flatpakrepo
[[ -f $repo ]] || repo=https://dl.flathub.org/repo/flathub.flatpakrepo
command -v flatpak >/dev/null || { echo "flatpak が必要です" >&2; exit 127; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CACHE_HOME="$tmp/cache"
export XDG_CONFIG_HOME="$tmp/config" FLATPAK_USER_DIR="$tmp/data/flatpak"
export FLATPAK_SYSTEM_DIR="$tmp/system" FLATPAK_CONFIG_DIR="$tmp/etc" LC_ALL=C

probe() {
  flatpak --user remote-add flathub "$repo" &&
    flatpak --user remote-ls --arch=aarch64 --app --columns=application flathub > "$tmp/apps"
}
if ! probe 2>"$tmp/log"; then
  cat "$tmp/log" >&2
  if grep -Eqi 'certificate|TLS|SSL|\[60\]' "$tmp/log"; then
    echo "端末の日時とシステムの信頼済みCA、プロキシの設定を確認してください。" >&2
  elif grep -Eqi 'GPG|signature' "$tmp/log"; then
    echo "署名の検証に失敗しました。配布元と登録鍵を確認してください。" >&2
  fi
  exit 1
fi
cat "$tmp/log" >&2
count=$(grep -Ec '^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+){2,}$' "$tmp/apps" || true)
if (( count == 0 )); then
  echo "Flathub から ARM64 アプリの一覧を取得できませんでした。" >&2
  exit 1
fi
echo "Flathub ARM64: $count"
