[CmdletBinding()]
# -Picture FILE: draw the window into a PNG and end (.github/workflows/windows.yml).
param([string]$Picture)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows required' }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Omarchy A'
$form.ClientSize = New-Object Drawing.Size(620,664)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object Drawing.Font('Yu Gothic UI',10)
$form.AutoScaleMode = 'Dpi'
function Add-OrchardControl($parent,$kind,$caption,$x,$y,$width,$height) {
    $control = New-Object "System.Windows.Forms.$kind"
    $control.Text = $caption
    $control.SetBounds($x,$y,$width,$height)
    $parent.Controls.Add($control)
    return $control
}
$engine = (Get-Process -Id $PID).Path
if ([IO.Path]::GetFileName($engine) -notin 'pwsh.exe','powershell.exe') { throw 'Run from PowerShell.' }
function Start-OrchardScript([string]$file,[string[]]$parameters) {
    $path = Join-Path $PSScriptRoot $file
    if (!(Test-Path -LiteralPath $path)) { throw "$file がありません。tools/windows フォルダーごと保存してください。" }
    $arguments = @('-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File',('"' + $path + '"')) + $parameters
    Start-Process -FilePath $engine -WorkingDirectory $PSScriptRoot -ArgumentList $arguments
}

$direct = Add-OrchardControl $form GroupBox 'この PC から直接（おすすめ）' 12 10 596 286
$null = Add-OrchardControl $direct Label 'iPad を PC に USB 接続します。WSL2 と usbipd-win は自動で準備します。' 14 28 570 24
$null = Add-OrchardControl $direct Label '自分でビルドした release.toml（空欄なら公式版）' 14 58 570 22
$fileBox = Add-OrchardControl $direct TextBox '' 14 82 470 28
$browse = Add-OrchardControl $direct Button '参照…' 492 80 90 30

$pi = Add-OrchardControl $form GroupBox 'Raspberry Pi 経由' 12 306 596 190
$null = Add-OrchardControl $pi Label 'Pi の SSH 接続先' 14 30 130 24
$targetBox = Add-OrchardControl $pi TextBox 'pi@raspberrypi.local' 150 28 432 28
$null = Add-OrchardControl $pi Label 'Pi の release.toml' 14 64 130 24
$manifestBox = Add-OrchardControl $pi TextBox '' 150 62 432 28

$build = Add-OrchardControl $form GroupBox 'このフォークをビルド（GitHub CLI が必要）' 12 506 596 86
$null = Add-OrchardControl $build Label '再開する実行 ID' 14 38 120 24
$runBox = Add-OrchardControl $build TextBox '' 138 35 130 28

function Get-PiTarget {
    $target = $targetBox.Text.Trim()
    if ($target -notmatch '^[a-z0-9_][a-z0-9_.-]*@[a-z0-9][a-z0-9.-]*\z') { throw 'Pi の接続先を user@host 形式で入力してください。' }
    return $target
}
function Start-OrchardTask([string]$mode) {
    switch -Regex ($mode) {
        '^Direct(Check|Install|LaunchTrial|Launch|Trial|Backup|Restore)$' {
            $action = $Matches[1]
            $parameters = @('-Action',$action)
            $file = $fileBox.Text.Trim().Trim('"')
            if ($action -eq 'Install' -and $file) {
                if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw 'release.toml が見つかりません。' }
                $parameters += @('-Manifest',('"' + $file + '"'))
            }
            Start-OrchardScript 'Install-Orchard.ps1' $parameters
        }
        '^Pi(Check|Setup|Install|Launch)$' {
            $action = $Matches[1]
            $parameters = @('-Target',(Get-PiTarget),'-Action',$action)
            $manifest = $manifestBox.Text.Trim()
            if ($action -eq 'Install' -and $manifest) {
                if ($manifest -cnotmatch '^/[A-Za-z0-9_./-]+/release\.toml\z') { throw 'Pi 上の release.toml を絶対パスで入力するか、空欄にして公式版を選んでください。' }
                $parameters += @('-PiManifest',$manifest)
            }
            Start-OrchardScript 'Start-Orchard.ps1' $parameters
        }
        '^(Build|Copy)$' {
            $parameters = @()
            $number = $runBox.Text.Trim()
            if ($number) {
                if ($number -notmatch '^[1-9][0-9]{0,17}\z') { throw '実行 ID は正の整数です。' }
                $parameters += @('-RunId',$number)
            }
            if ($mode -eq 'Copy') { $parameters += @('-Target',(Get-PiTarget)) }
            Start-OrchardScript 'Build-Orchard.ps1' $parameters
        }
    }
}
function Add-OrchardButton($parent,[string]$mode,[string]$caption,$x,$y,$width,$height) {
    $button = Add-OrchardControl $parent Button $caption $x $y $width $height
    $button.Tag = $mode
    $button.Add_Click({
        try { Start-OrchardTask $this.Tag }
        catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Omarchy A') }
    })
}
Add-OrchardButton $direct 'DirectCheck' '状態を確認' 14 126 180 44
Add-OrchardButton $direct 'DirectInstall' 'インストール' 208 126 180 44
Add-OrchardButton $direct 'DirectLaunch' '端末を起動' 402 126 180 44
Add-OrchardButton $direct 'DirectTrial' 'お試し（iPad は変更なし）' 14 177 277 44
Add-OrchardButton $direct 'DirectLaunchTrial' 'お試しを起動' 305 177 277 44
Add-OrchardButton $direct 'DirectBackup' 'データをこの PC に保存' 14 228 277 44
Add-OrchardButton $direct 'DirectRestore' '保存したデータを戻す' 305 228 277 44
Add-OrchardButton $pi 'PiCheck' '接続・USB 診断' 14 106 134 60
Add-OrchardButton $pi 'PiSetup' 'Pi に CLI を導入' 159 106 134 60
Add-OrchardButton $pi 'PiInstall' 'インストール' 304 106 134 60
Add-OrchardButton $pi 'PiLaunch' '端末を起動' 449 106 134 60
Add-OrchardButton $build 'Build' 'PC に取得' 282 30 145 40
Add-OrchardButton $build 'Copy' '取得して Pi に転送' 437 30 145 40
$browse.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'release.toml|release.toml'
    $dialog.InitialDirectory = $PSScriptRoot
    if ($dialog.ShowDialog($form) -eq 'OK') { $fileBox.Text = $dialog.FileName }
    $dialog.Dispose()
})
$null = Add-OrchardControl $form Label '先にバックアップを取ってください。結果は別の画面に表示します。インストールは、その画面で INSTALL と入力するまで始まりません。' 16 602 588 52
if ($Picture) {
    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
    $bitmap = New-Object Drawing.Bitmap $form.Width,$form.Height
    $form.DrawToBitmap($bitmap,(New-Object Drawing.Rectangle 0,0,$form.Width,$form.Height))
    $bitmap.Save([IO.Path]::GetFullPath($Picture))
    $bitmap.Dispose()
} else {
    [void]$form.ShowDialog()
}
$form.Dispose()
