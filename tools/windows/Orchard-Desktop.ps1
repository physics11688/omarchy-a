[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows required' }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Omarchy A  |  iPad 7'
$form.ClientSize = New-Object Drawing.Size(620,480)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object Drawing.Font('Yu Gothic UI',10)
$form.AutoScaleMode = 'Dpi'
function Add-OrchardControl($kind,$caption,$x,$y,$width,$height) {
    $control = New-Object "System.Windows.Forms.$kind"
    $control.Text = $caption
    $control.SetBounds($x,$y,$width,$height)
    $form.Controls.Add($control)
    return $control
}
$null = Add-OrchardControl Label 'Windows  ›  GitHub Actions  ›  Raspberry Pi  ›  iPad' 20 15 580 26
$null = Add-OrchardControl Label 'Pi の SSH 接続先' 20 55 150 26
$targetBox = Add-OrchardControl TextBox 'pi@raspberrypi.local' 175 53 420 30
$null = Add-OrchardControl Label '再開する実行 ID' 20 95 150 26
$runBox = Add-OrchardControl TextBox '' 175 93 180 30
$null = Add-OrchardControl Label '新しいビルドは空欄' 365 96 220 26
$null = Add-OrchardControl Label 'Pi 上の release.toml の絶対パス（インストール時のみ必須）' 20 134 580 24
$manifestBox = Add-OrchardControl TextBox '' 20 163 575 30
$null = Add-OrchardControl Label "iPad は Pi に USB 接続します。処理結果は別の PowerShell 画面に表示されます。" 20 205 582 34
$engine = (Get-Process -Id $PID).Path
if ([IO.Path]::GetFileName($engine) -notin 'pwsh.exe','powershell.exe') { throw 'Run from PowerShell.' }
function Start-OrchardTask([string]$mode) {
    $target = $targetBox.Text.Trim()
    $number = $runBox.Text.Trim()
    $manifest = $manifestBox.Text.Trim()
    if ($mode -ne 'Build' -and $target -notmatch '^[a-z0-9_][a-z0-9_.-]*@[a-z0-9][a-z0-9.-]*\z') {
        throw 'Pi の接続先を user@host 形式で入力してください。'
    }
    if ($mode -in 'Build','Copy') {
        $scriptFile = 'Build-Orchard.ps1'
        $parameters = @()
        if ($number) {
            if ($number -notmatch '^[1-9][0-9]{0,17}\z') { throw '実行 ID は正の整数です。' }
            $parameters += @('-RunId',$number)
        }
        if ($mode -eq 'Copy') { $parameters += @('-Target',$target) }
    } else {
        $scriptFile = 'Start-Orchard.ps1'
        $parameters = @('-Target',$target,'-Action',$mode)
        if ($mode -eq 'Install') {
            if ($manifest -cnotmatch '^/[A-Za-z0-9_./-]+/release\.toml\z') { throw '転送完了時に表示された Pi 上の release.toml のパスを入力してください。' }
            $parameters += @('-PiManifest',$manifest)
        }
    }
    $path = Join-Path $PSScriptRoot $scriptFile
    $arguments = @('-NoProfile','-NoExit','-File',('"' + $path + '"')) + $parameters
    Start-Process -FilePath $engine -WorkingDirectory $PSScriptRoot -ArgumentList $arguments
}
$buttons = @(
    @('Check','接続・USB 診断'), @('Setup','Pi に CLI を導入'),
    @('Build','PC にビルドを取得'), @('Copy','ビルドを取得して Pi に転送'),
    @('Launch','DFU から起動'), @('Install','インストール確認へ')
)
for ($i=0; $i -lt $buttons.Count; $i++) {
    $button = Add-OrchardControl Button $buttons[$i][1] (20+293*($i%2)) (244+55*[math]::Floor($i/2)) 282 46
    $button.Tag = $buttons[$i][0]
    $button.Add_Click({
        try { Start-OrchardTask $this.Tag }
        catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Omarchy A') }
    })
}
$null = Add-OrchardControl Label '書き込み前にバックアップを取り、機種と容量を確認してください。インストールは別画面で INSTALL と入力するまで開始しません。' 20 419 575 56
[void]$form.ShowDialog()
$form.Dispose()
