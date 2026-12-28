# Omarchy A を Windows から直接インストール・起動する。
# iPad との通信は Orchard（Linux 版）が WSL2 の中で行い、USB は usbipd-win が渡す。
# 専用の WSL 環境 "Orchard" だけを使い、ほかのディストリビューションには触れない。
#   .\Install-Orchard.ps1                          準備とインストール（公式版）
#   .\Install-Orchard.ps1 -Manifest C:\...\release.toml  自分のビルドをインストール
#   .\Install-Orchard.ps1 -Action Launch           インストール済みの端末を起動
#   .\Install-Orchard.ps1 -Action Check            状態の確認だけ（何も変更しない）
[CmdletBinding()]
param(
    [ValidateSet('Install','Launch','Setup','Check')]
    [string]$Action = 'Install',
    [string]$Manifest,
    [ValidateSet('stable','edge')]
    [string]$Channel = 'stable'
)
$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose 'No console' }
$distro = 'Orchard'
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
# Base64 needs no quoting on the way through PowerShell and wsl.exe, and
# leaves standard input alone. --exec also skips Ubuntu's first-run questions.
function Invoke-Linux([string]$script) {
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($script.Replace("`r", '')))
    $file = '/root/.orchard-windows.sh'
    & wsl.exe --distribution $distro --user root --cd / --exec /bin/bash -c "echo $encoded|base64 -d>$file&&exec /bin/bash $file"
    if ($LASTEXITCODE -ne 0) { throw "Orchard が終了コード $LASTEXITCODE で終わりました。上の表示を確認してください。" }
}

# The Orchard command line, checked against its release's checksums by its own
# installer, replaced when a newer one is out.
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
        $apple = (Read-Program (Get-UsbipdPath) @('list')).Text -split '\r?\n' | Where-Object { $_ -match '^\d+-\d+\s+(05ac:(12|41|1014)|1209:316d)' }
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

if ($Action -eq 'Check') { Show-Status; return }
if ($Action -eq 'Launch' -and !((Get-WslVersion) -and (Test-Distro))) {
    throw 'この PC の準備がまだです。先にインストールを実行してください。'
}
Install-Wsl
Install-Usbipd
Install-Distro
Write-Step 'Orchard と USB の共有を準備します（Windows が一度だけ許可を求めます）'
Invoke-Linux $prepare

if ($Action -eq 'Setup') { Write-Host '準備ができました。'; return }
if ($Action -eq 'Launch') {
    Write-Step '端末を起動します'
    Set-KeepAwake $true
    try { Invoke-Linux 'export PATH="/root/.local/bin:$PATH"; exec orchard launch' } finally { Set-KeepAwake $false }
    return
}

Write-Step 'インストール'
Write-Host '- iPad を USB-A → Lightning などのデータ対応ケーブルで PC に直接つなぎ、ロックを解除して「信頼」を選びます。'
Write-Host '- 途中で DFU モードへの操作が必要です。画面の案内に従ってください。'
Write-Host '- ノート PC は電源につなぎ、ふたを開けたままにしてください（実行中の自動スリープは止めます）。'
Write-Warning '端末のデータが消えることがあります。必要なものは先にバックアップしてください。'
if ((Read-Host '続けるには INSTALL と入力') -cne 'INSTALL') { Write-Host '中止しました。端末は変更していません。'; return }
Set-KeepAwake $true
try {
  if ($Manifest) {
    $path = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Manifest))
    Invoke-Linux ('set -eu; export PATH="/root/.local/bin:$PATH"; path=$(wslpath -u "$(echo ' + $path + ' | base64 -d)"); exec orchard install "$path"')
  } else {
    Invoke-Linux ('export PATH="/root/.local/bin:$PATH"; exec orchard install omarchy-a --channel ' + $Channel)
  }
} finally { Set-KeepAwake $false }
Write-Host ''
Write-Host '完了しました。完全に電源を切った後は、PC につないで -Action Launch で起動します。' -ForegroundColor Green
