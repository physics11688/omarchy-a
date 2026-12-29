# Omarchy A を Windows から直接インストール・起動する。
# iPad との通信は Orchard（Linux 版）が WSL2 の中で行い、USB は usbipd-win が渡す。
# 専用の WSL 環境 "Orchard" だけを使い、ほかのディストリビューションには触れない。
#   .\Install-Orchard.ps1                          準備とインストール（この日本語版）
#   .\Install-Orchard.ps1 -Official                公式版をインストール
#   .\Install-Orchard.ps1 -Action Wifi             インストール済みの端末に Wi-Fi を登録
#   .\Install-Orchard.ps1 -Manifest C:\...\release.toml  自分のビルドをインストール
#   .\Install-Orchard.ps1 -Action Launch           インストール済みの端末を起動
#   .\Install-Orchard.ps1 -Action Trial            iPad の中身を変えずに、PC 上のファイルに入れて試す
#   .\Install-Orchard.ps1 -Action LaunchTrial      試したものをもう一度起動
#   .\Install-Orchard.ps1 -Action Backup           端末のファイル・設定・アプリ一覧をこの PC に保存
#   .\Install-Orchard.ps1 -Action Restore          最新のバックアップを端末に戻す（-Backup で指定も可）
#   .\Install-Orchard.ps1 -Action Check            状態の確認だけ（何も変更しない）
[CmdletBinding()]
param(
    [ValidateSet('Install','Launch','Setup','Check','Backup','Restore','Trial','LaunchTrial','Wifi')]
    [string]$Action = 'Install',
    [string]$Manifest,
    [switch]$Official,
    [ValidateSet('stable','edge')]
    [string]$Channel = 'stable',
    [string]$Backup,
    # USB の代わりに Wi-Fi で Backup / Restore するときの端末のアドレス
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9.:-]*\z')]
    [string]$Address
)
$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose 'No console' }
$distro = 'Orchard'
$repository = 'physics11688/omarchy-a'
$image = 'Ubuntu-24.04'
$minimumWsl = [version]'2.4.4'      # wsl --install --name
$minimumUsbipd = [version]'4.2.0'   # usbipd policy

function Write-Step([string]$text) { Write-Host ''; Write-Host "==> $text" -ForegroundColor Cyan }

# Windows PowerShell 5.1 turns a program's stderr into a terminating error
# under 'Stop' once it is redirected, so read programs under 'Continue'.
function Read-Program([string]$program, [string[]]$arguments) {
    $ErrorActionPreference = 'Continue'
    if (!(Get-Command $program -CommandType Application -ErrorAction SilentlyContinue)) {
        return [pscustomobject]@{ Code = 127; Text = '' }
    }
    $text = & $program @arguments 2>$null | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text.Replace([string][char]0, '') }
}

function Get-VersionIn([string]$text) {
    if ($text -match '(\d+\.\d+\.\d+)') { return [version]$Matches[1] }
    return $null
}

function Get-WslVersion {
    $answer = Read-Program 'wsl.exe' @('--version')
    if ($answer.Code -ne 0) { return $null }   # not installed, or the inbox WSL
    return Get-VersionIn $answer.Text
}

function Get-UsbipdPath {
    $found = Get-Command usbipd.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.Source }
    # A program installed a moment ago is not on this window's PATH yet.
    if ($env:ProgramFiles) {
        $path = Join-Path $env:ProgramFiles 'usbipd-win\usbipd.exe'
        if (Test-Path -LiteralPath $path) { return $path }
    }
    return $null
}

function Get-UsbipdVersion {
    $path = Get-UsbipdPath
    if (!$path) { return $null }
    return Get-VersionIn (Read-Program $path @('--version')).Text
}

# Rows of the devices Orchard works with: iPadOS, recovery, DFU, Pongo, m1n1,
# Omarchy. One on a hub usbipd cannot share has no bus id, and is not listed.
function Get-ConnectedDevice {
    return @((Read-Program (Get-UsbipdPath) @('list')).Text -split '\r?\n' | Where-Object { $_ -match '^\d+-\d+\s+(05ac:(12|41|1014)|1209:316d)' })
}

# Orchard gives up at once when Windows has no device to hand to WSL.
function Wait-Device([int]$seconds = 300) {
    if (Get-ConnectedDevice) { return }
    Write-Step 'iPad / iPhone を待っています'
    Write-Host '- 充電専用ではないデータ対応ケーブルで、ハブを通さず PC に直接つなぎます。'
    Write-Host '- 画面のロックを解除し、「信頼」が出たら押します。'
    Write-Host '- つないであるのに進まないときは、ケーブルを挿し直すか、別の USB ポートを使います。'
    $end = (Get-Date).AddSeconds($seconds)
    while (!(Get-ConnectedDevice)) {
        if ((Get-Date) -ge $end) { throw 'Windows が iPad / iPhone を見つけられませんでした。端末は変更していません。別のケーブルか USB ポートでつなぎ、もう一度実行してください。' }
        Start-Sleep -Seconds 2
    }
    Write-Host '見つかりました。' -ForegroundColor Green
}

function Test-Distro {
    $names = (Read-Program 'wsl.exe' @('--list','--quiet')).Text -split '\r?\n' | ForEach-Object { $_.Trim() }
    return $names -contains $distro
}

function Invoke-Elevated([string[]]$arguments) {
    Write-Host "管理者権限で実行: wsl.exe $($arguments -join ' ')"
    try { $process = Start-Process -FilePath wsl.exe -ArgumentList $arguments -Verb RunAs -Wait -PassThru }
    catch { throw '管理者の確認が拒否されたか、開けませんでした。もう一度実行し、確認画面で「はい」を選んでください。' }
    return $process.ExitCode
}

function Install-Wsl {
    $version = Get-WslVersion
    if ($version -and $version -ge $minimumWsl) { Write-Host "WSL $version"; return }
    if ($version) {
        Write-Step "WSL を更新します（$version → $minimumWsl 以降）"
        $code = Invoke-Elevated @('--update')
    } else {
        Write-Step 'WSL2 をインストールします'
        $code = Invoke-Elevated @('--install','--no-distribution')
    }
    $version = Get-WslVersion
    if (!$version -or $version -lt $minimumWsl) {
        throw "WSL の準備が終わっていません（終了コード $code）。Windows を再起動してから、もう一度実行してください。それでも進まない場合は https://aka.ms/wslinstall を参照してください。"
    }
}

function Install-Usbipd {
    $version = Get-UsbipdVersion
    if ($version -and $version -ge $minimumUsbipd) { Write-Host "usbipd-win $version"; return }
    if (!(Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) {
        throw 'winget が見つかりません。https://github.com/dorssel/usbipd-win/releases/latest から .msi を入れて、もう一度実行してください。'
    }
    $verb = 'install'
    if ($version) { $verb = 'upgrade' }
    Write-Step 'USB を WSL に渡す usbipd-win を入れます'
    & winget.exe $verb --exact --id dorssel.usbipd-win --source winget
    $code = $LASTEXITCODE
    $version = Get-UsbipdVersion
    if (!$version -or $version -lt $minimumUsbipd) {
        throw "usbipd-win を準備できませんでした（winget の終了コード $code）。再起動してからもう一度実行してください。"
    }
}

# USB reaches WSL 2 only, and a PC may be set to make new environments WSL 1.
function Get-DistroGeneration {
    foreach ($line in (Read-Program 'wsl.exe' @('--list','--verbose')).Text -split '\r?\n') {
        if ($line -match ('^[\s*]*' + $distro + '\s+\S+\s+([12])\s*$')) { return [int]$Matches[1] }
    }
    return 0
}

function Set-DistroGeneration {
    if ((Get-DistroGeneration) -ne 1) { return }
    Write-Step "WSL 環境 $distro を WSL2 に変換します"
    & wsl.exe --set-version $distro 2
    if ($LASTEXITCODE -ne 0) { throw 'WSL2 に変換できませんでした。BIOS/UEFI の仮想化（Intel VT-x / AMD-V）が有効か確認してください。' }
}

function Install-Distro {
    if (Test-Distro) { Write-Host "WSL 環境 $distro"; Set-DistroGeneration; return }
    Write-Step "専用の WSL 環境 $distro を作ります（$image）"
    & wsl.exe --install --distribution $image --name $distro --no-launch
    $code = $LASTEXITCODE
    if ($code -ne 0 -or !(Test-Distro)) {
        throw "WSL 環境を作れませんでした（終了コード $code）。Windows を再起動し、BIOS/UEFI の仮想化（Intel VT-x / AMD-V）が有効か確認してから、もう一度実行してください。"
    }
    Set-DistroGeneration
}

# A PC that falls asleep halfway through writing leaves an unfinished system.
# Linux in WSL cannot hold Windows awake, so this process does while it runs.
function Set-KeepAwake([bool]$on) {
    try {
        if (!('OrchardPower' -as [type])) {
            Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class OrchardPower { [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags); }'
        }
        $flags = [uint32]2147483648            # ES_CONTINUOUS
        if ($on) { $flags = [uint32]2147483649 }   # with ES_SYSTEM_REQUIRED
        $null = [OrchardPower]::SetThreadExecutionState($flags)
    } catch { Write-Verbose "Cannot hold the PC awake: $_" }
}

# Runs $script in the environment's bash with this window as its terminal: the
# installer asks questions there, so the output is never piped or captured.
# vhci-hcd is WSL's side of the USB: until it is loaded, Orchard takes WSL for
# a system without USB and stops instead of waiting for the device.
# Base64 needs no quoting on the way through PowerShell and wsl.exe, and
# leaves standard input alone. --exec also skips Ubuntu's first-run questions.
function Invoke-Linux([string]$script) {
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("modprobe vhci-hcd 2>/dev/null || true`n" + $script.Replace("`r", '')))
    $file = '/root/.orchard-windows.sh'
    & wsl.exe --distribution $distro --user root --cd / --exec /bin/bash -c "echo $encoded|base64 -d>$file&&exec /bin/bash $file"
    if ($LASTEXITCODE -ne 0) { throw "Orchard が終了コード $LASTEXITCODE で終わりました。上の表示を確認してください。" }
}

# The Orchard command line, checked against its release's checksums by its own
# installer, replaced when a newer one is out.
# What runs on the device travels with this script: the system there may be one
# that does not have it yet.
function Get-DeviceCommand([string]$name) {
    foreach ($path in (Join-Path $PSScriptRoot $name),(Join-Path $PSScriptRoot "../../desktop/shell/bin/$name")) {
        if (Test-Path -LiteralPath $path) { return [IO.File]::ReadAllText((Resolve-Path -LiteralPath $path).ProviderPath).Replace("`r", '') }
    }
    throw "$name がありません。tools/windows のファイルを一式そろえてください。"
}

function ConvertTo-Base64([string]$text) { return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)) }

function Invoke-Data([string]$command, [string]$file) {
    $reach = ''
    if ($Address) { $reach = "--host $Address" }
    Set-KeepAwake $true
    try { Invoke-Linux ($data.Replace('@SCRIPT@', (ConvertTo-Base64 (Get-DeviceCommand 'omarchy-data'))).Replace('@FILE@', (ConvertTo-Base64 $file)).Replace('@REACH@', $reach).Replace('@COMMAND@', $command)) }
    finally { Set-KeepAwake $false }
}

# The network is asked for before the long part, as Raspberry Pi Imager does.
# Name and password go on in the environment of this process and of WSL
# (WSLENV): never on a command line or in a file of this PC.
function Read-Wifi {
    $name = $env:OMARCHY_WIFI_NAME
    $key = $env:OMARCHY_WIFI_KEY
    if ($null -eq $name) {
        $current = ''
        foreach ($line in (Read-Program 'netsh.exe' @('wlan','show','interfaces')).Text -split '\r?\n') {
            if ($line -match '^\s*SSID\s*:\s*(.+?)\s*$') { $current = $Matches[1]; break }
        }
        Write-Step '端末でつなぐ Wi-Fi（起動したら自動でつながります）'
        $hint = '空欄なら後で設定'
        if ($current) { $hint = "Enter で「$current」、- で後で設定" }
        $name = Read-Host "Wi-Fi の名前（$hint）"
        if (!$name) { $name = $current }
        if ($name -eq '-') { $name = '' }
        if ($name) {
            $secret = Read-Host 'Wi-Fi のパスワード（ないときは空欄）' -AsSecureString
            $key = (New-Object System.Net.NetworkCredential '', $secret).Password
        }
    }
    if (!$name) { $env:OMARCHY_WIFI_NAME = ''; $env:OMARCHY_WIFI_KEY = ''; return $false }
    $length = [Text.Encoding]::UTF8.GetByteCount($name)
    if ($length -gt 32) { throw 'Wi-Fi の名前が長すぎます。' }
    if ($key -and $key -notmatch '^([\x20-\x7e]{8,63}|[0-9a-fA-F]{64})\z') { throw 'Wi-Fi のパスワードは8〜63文字の半角英数字と記号です。' }
    $env:OMARCHY_WIFI_NAME = $name
    $env:OMARCHY_WIFI_KEY = $key
    $env:WSLENV = (@($env:WSLENV -split ':' | Where-Object { $_ -and $_ -notlike 'OMARCHY_WIFI_*' }) + 'OMARCHY_WIFI_NAME','OMARCHY_WIFI_KEY') -join ':'
    return $true
}

# Waits for the system on the cable, up to @WAIT@ seconds, then hands it the network.
$wifi = @'
set -uo pipefail
export PATH="/root/.local/bin:$PATH"
on_device() { orchard exec -- "$@"; }
echo '端末が起動するのを待って Wi-Fi を登録します…'
end=$((SECONDS + @WAIT@))
until on_device true </dev/null >/dev/null 2>&1; do
  if [ $SECONDS -ge $end ]; then
    echo '端末に接続できず、Wi-Fi は未登録です。端末の画面で設定するか、起動後に「Wi-Fi を登録」を押してください。' >&2
    exit 0
  fi
  sleep 5
done
script=$(mktemp)
remote=
trap 'rm -f "$script"; [ -z "$remote" ] || on_device rm -f "$remote" </dev/null >/dev/null 2>&1' EXIT
echo @SCRIPT@ | base64 -d > "$script"
remote=$(on_device mktemp /tmp/omarchy-wifi.XXXXXXXX </dev/null)
[[ $remote =~ ^/tmp/omarchy-wifi\.[A-Za-z0-9]+$ ]] && orchard push "$script" "$remote" >/dev/null || { echo 'Wi-Fi を登録できませんでした。端末の画面で設定してください。' >&2; exit 0; }
# The session on the screen, which saves it, may need a moment longer.
for try in 1 2 3 4 5 6; do
  if printf '%s\n%s\n' "$OMARCHY_WIFI_NAME" "$OMARCHY_WIFI_KEY" | on_device bash "$remote" -; then
    echo 'Wi-Fi を登録しました。'
    exit 0
  fi
  sleep 10
done
echo 'Wi-Fi を登録できませんでした。端末の画面で設定してください。' >&2
'@

function Send-Wifi([int]$wait) {
    try { Invoke-Linux ($wifi.Replace('@SCRIPT@', (ConvertTo-Base64 (Get-DeviceCommand 'omarchy-wifi-add'))).Replace('@WAIT@', "$wait")) }
    finally { $env:OMARCHY_WIFI_NAME = ''; $env:OMARCHY_WIFI_KEY = '' }
}

# This fork's newest build, by the address of its index; its name is checked
# before it becomes part of a command.
function Get-Source {
    if ($Official) { return "omarchy-a --channel $Channel" }
    $address = "https://github.com/$repository/releases/download"
    try { $latest = Invoke-RestMethod -UseBasicParsing -Uri "$address/dev/latest.json" }
    catch { throw "この日本語版のビルドを取得できませんでした。ネット接続を確認するか、-Official で公式版を入れてください。（$($_.Exception.Message)）" }
    if ($latest -is [byte[]]) { $latest = [Text.Encoding]::UTF8.GetString($latest) }
    if ($latest -is [string]) { $latest = $latest | ConvertFrom-Json }
    if ($latest.name -notmatch '^dev-[0-9]{8}\.[0-9]{4}\z') { throw 'ビルドの情報を読み取れませんでした。' }
    Write-Host "日本語版 $($latest.name)"
    return "$address/$($latest.name)/index.toml"
}

$data = @'
set -euo pipefail
export PATH="/root/.local/bin:$PATH"
command -v zstd >/dev/null && command -v gpg >/dev/null || { apt-get update; DEBIAN_FRONTEND=noninteractive apt-get install -y zstd gpg gpg-agent; }
file=$(wslpath -u "$(echo @FILE@ | base64 -d)")
script=$(mktemp)
remote=
gpg_home=$(mktemp -d)
on_device() { orchard exec @REACH@ -- "$@"; }
cleanup() {
  rm -rf "$script" "$gpg_home"
  [ "@COMMAND@" != backup ] || rm -f "$file.part"
  [ -z "$remote" ] || on_device rm -f "$remote" </dev/null >/dev/null 2>&1 || true
}
trap cleanup EXIT
# The passphrase goes to gpg on a descriptor of its own: never on a command
# line, in a file or to the device.
ask() { printf '%s: ' "$1"; IFS= read -rs answer; echo; }
crypt() { gpg --homedir "$gpg_home" --batch --quiet --no-symkey-cache --pinentry-mode loopback --passphrase-fd 9 "$@" 9<<< "$passphrase"; }
echo @SCRIPT@ | base64 -d > "$script"
if ! on_device true </dev/null; then
  if [ -n "@REACH@" ]; then
    echo '端末に接続できません。初回だけ、USB でつないで Backup か Restore を実行してください（接続の許可が登録されます）。' >&2
    exit 1
  fi
  echo '端末に接続する許可を登録します。端末のパスワードを入力してください。'
  orchard ssh-access
  on_device true </dev/null
fi
if [ "@COMMAND@" = backup ]; then
  echo 'バックアップを暗号化するパスフレーズを決めてください（8文字以上）。忘れると誰にも戻せません。'
  ask 'パスフレーズ'; passphrase=$answer
  ask 'もう一度'
  [ "$passphrase" = "$answer" ] || { echo '2回の入力が一致しません。' >&2; exit 1; }
  [ "${#passphrase}" -ge 8 ] || { echo '8文字以上にしてください。' >&2; exit 1; }
elif [[ $file == *.gpg ]]; then
  ask 'バックアップのパスフレーズ'; passphrase=$answer
fi
remote=$(on_device mktemp /tmp/omarchy-data.XXXXXXXX </dev/null)
[[ $remote =~ ^/tmp/omarchy-data\.[A-Za-z0-9]+$ ]] || { echo '端末に一時ファイルを作れませんでした。' >&2; exit 1; }
orchard push @REACH@ "$script" "$remote"
if [ "@COMMAND@" = backup ]; then
  on_device env OMARCHY_DATA_LANGUAGE=ja bash "$remote" backup - </dev/null |
    crypt --symmetric --cipher-algo AES256 --s2k-digest-algo SHA512 --s2k-count 65011712 --compress-algo none > "$file.part"
  # Read back whole before it gets its name: a cable that slipped shows here.
  crypt --decrypt "$file.part" | zstd -tq
  mv "$file.part" "$file"
  echo "保存しました: $(du -h "$file" | cut -f1)"
else
  plain() { if [[ $file == *.gpg ]]; then crypt --decrypt "$file"; else cat "$file"; fi; }
  plain | zstd -tq || { echo 'バックアップを読めません。パスフレーズが違うか、ファイルが壊れています。端末は変更していません。' >&2; exit 1; }
  plain | on_device env OMARCHY_DATA_LANGUAGE=ja bash "$remote" restore -
  on_device sh -c 'command -v omarchy-data >/dev/null || install -Dm755 "$1" "$HOME/.local/bin/omarchy-data"' sh "$remote" </dev/null
fi
'@

$prepare = @'
set -euo pipefail
export PATH="/root/.local/bin:$PATH"
missing=
command -v curl >/dev/null || missing="$missing curl ca-certificates"
command -v ssh-keygen >/dev/null || missing="$missing openssh-client"
if [ -n "$missing" ]; then
  apt-get update
  # shellcheck disable=SC2086
  DEBIAN_FRONTEND=noninteractive apt-get install -y $missing
fi
script=$(mktemp)
trap 'rm -f "$script"' EXIT
if curl -fsSL --retry 3 -o "$script" https://github.com/OrchardLinux/tools/releases/latest/download/install.sh; then
  sh "$script" --cli
elif command -v orchard >/dev/null; then
  echo '更新を確認できないため、導入済みの Orchard を使います。' >&2
else
  echo 'Orchard をダウンロードできませんでした。ネット接続を確認してください。' >&2
  exit 1
fi
orchard setup usbipd
'@

function Show-Status {
    $wsl = Get-WslVersion
    $usbipd = Get-UsbipdVersion
    $ready = $wsl -and (Test-Distro)
    Write-Host "Windows      $([Environment]::OSVersion.Version)"
    Write-Host "WSL          $(if ($wsl) { $wsl } else { '未導入' })（$minimumWsl 以降が必要）"
    Write-Host "usbipd-win   $(if ($usbipd) { $usbipd } else { '未導入' })（$minimumUsbipd 以降が必要）"
    Write-Host "WSL 環境     $(if ($ready) { $distro } else { '未作成' })"
    if ($usbipd) {
        $apple = Get-ConnectedDevice
        if ($apple) { Write-Host "接続中の端末:`n$($apple -join "`n")" } else { Write-Host '接続中の端末: なし（ケーブルと「このコンピュータを信頼」を確認）' }
    }
    if ($ready) {
        Invoke-Linux 'export PATH="/root/.local/bin:$PATH"; if command -v orchard >/dev/null; then orchard doctor || true; else echo "Orchard: 未導入"; fi'
    }
}

if ($env:OS -ne 'Windows_NT') { throw 'Windows で実行してください。' }
if ([Environment]::OSVersion.Version.Build -lt 19041 -and [Environment]::OSVersion.Platform -eq 'Win32NT') {
    throw 'Windows 11、または Windows 10 バージョン 2004 以降が必要です。'
}
if ($Manifest) {
    if ($Action -ne 'Install') { throw '-Manifest は Install でだけ使えます。' }
    $item = Get-Item -LiteralPath $Manifest
    if ($item.PSIsContainer) { $item = Get-Item -LiteralPath (Join-Path $item.FullName 'release.toml') }
    if ($item.Extension -ne '.toml') { throw 'release.toml を指定してください。' }
    $Manifest = $item.FullName
}

$backups = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'OmarchyA-Backup'
if ($Backup -and $Action -ne 'Restore') { throw '-Backup は Restore でだけ使えます。' }
if ($Action -eq 'Restore') {
    if (!$Backup) {
        $latest = Get-ChildItem -Path $backups -Filter 'omarchy-*.tar.zst*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\.tar\.zst(\.gpg)?$' } | Sort-Object Name | Select-Object -Last 1
        if (!$latest) { throw "バックアップがありません（$backups）。-Backup でファイルを指定してください。" }
        $Backup = $latest.FullName
    }
    $Backup = (Get-Item -LiteralPath $Backup).FullName
}

if ($Action -eq 'Check') { Show-Status; return }
if ($Action -in 'Launch','LaunchTrial' -and !((Get-WslVersion) -and (Test-Distro))) {
    throw 'この PC の準備がまだです。先にインストールを実行してください。'
}
Install-Wsl
Install-Usbipd
Install-Distro
Write-Step 'Orchard と USB の共有を準備します（Windows が一度だけ許可を求めます）'
Invoke-Linux $prepare

if ($Action -eq 'Setup') { Write-Host '準備ができました。'; return }
if ($Action -eq 'Backup') {
    $null = New-Item -ItemType Directory -Force -Path $backups
    $target = Join-Path $backups ('omarchy-{0}.tar.zst.gpg' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Write-Step '端末のデータをこの PC に保存します（端末は Omarchy A を起動し、USB でつないでおきます）'
    Invoke-Data 'backup' $target
    Write-Host "保存先: $target" -ForegroundColor Green
    Write-Host '暗号化してあります。パスフレーズは別の場所に控えてください。'
    return
}
if ($Action -eq 'Restore') {
    Write-Step "端末にデータを戻します: $Backup"
    Write-Host '- 端末は Omarchy A を起動して USB でつなぎ、ブラウザなどのアプリを閉じておきます。'
    Write-Host '- 同じ場所にある今のファイルは、端末内に退避してから置き換えます。'
    if ((Read-Host '続けるには RESTORE と入力') -cne 'RESTORE') { Write-Host '中止しました。端末は変更していません。'; return }
    Invoke-Data 'restore' $Backup
    Write-Host '戻しました。端末を再起動し、端末のターミナルで omarchy-data apps を実行するとアプリも入れ直せます。' -ForegroundColor Green
    return
}
if ($Action -eq 'Wifi') {
    if (!(Read-Wifi)) { Write-Host '中止しました。'; return }
    Write-Host '端末は Omarchy A を起動して USB でつないでおきます。'
    Wait-Device
    Invoke-Linux 'export PATH="/root/.local/bin:$PATH"; orchard exec -- true </dev/null 2>/dev/null || { echo "端末のパスワードを入力してください（接続の許可を登録します）。"; orchard ssh-access; }'
    Send-Wifi 60
    return
}
if ($Action -eq 'Trial') {
    $source = Get-Source
    Write-Step 'お試し: iPadOS とそのデータは変えず、この PC 上のファイルに入れます'
    Write-Host '- 使う間は USB でつないだままにします。表示や読み込みは本番のインストールより遅くなります。'
    Write-Host '- 途中で DFU モードへの操作が必要です。終わると iPad は元の iPadOS で起動します。'
    Write-Host '- SSH を許可するか聞かれたら「はい」にすると、あとでデータを本番に移せます。'
}
if ($Action -in 'Launch','LaunchTrial','Trial') {
    $command = @{ Launch = 'orchard launch'; LaunchTrial = 'orchard launch --disk'; Trial = "orchard install $source --disk" }[$Action]
    if ($Action -ne 'Trial') { Write-Step '端末を起動します' }
    Wait-Device
    Set-KeepAwake $true
    try { Invoke-Linux ('export PATH="/root/.local/bin:$PATH"; exec ' + $command) } finally { Set-KeepAwake $false }
    return
}

if (!$Manifest) { $source = Get-Source }
$wifiGiven = Read-Wifi
Write-Step 'インストール'
Write-Host '- iPad を USB-A → Lightning などのデータ対応ケーブルで PC に直接つなぎ、ロックを解除して「信頼」を選びます。'
Write-Host '- 途中で DFU モードへの操作が必要です。画面の案内に従ってください。'
Write-Host '- ノート PC は電源につなぎ、ふたを開けたままにしてください（実行中の自動スリープは止めます）。'
Write-Warning '端末のデータが消えることがあります。必要なものは先にバックアップしてください（Omarchy A のデータは -Action Backup で保存し、後で -Action Restore で戻せます）。'
if ((Read-Host '続けるには INSTALL と入力') -cne 'INSTALL') { Write-Host '中止しました。端末は変更していません。'; return }
Wait-Device
# Wi-Fi goes to the new system over SSH on the cable: this PC's key must be let in.
$access = ''
if ($wifiGiven) { $access = ' --ssh' }
Set-KeepAwake $true
try {
  if ($Manifest) {
    $path = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Manifest))
    Invoke-Linux ('set -eu; export PATH="/root/.local/bin:$PATH"; path=$(wslpath -u "$(echo ' + $path + ' | base64 -d)"); exec orchard install "$path"' + $access)
  } else {
    Invoke-Linux ('export PATH="/root/.local/bin:$PATH"; exec orchard install ' + $source + $access)
  }
  if ($wifiGiven) { Send-Wifi 420 }
} finally { Set-KeepAwake $false }
Write-Host ''
Write-Host '完了しました。完全に電源を切った後は、PC につないで -Action Launch で起動します。' -ForegroundColor Green
