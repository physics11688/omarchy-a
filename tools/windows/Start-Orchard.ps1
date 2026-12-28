[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*@[a-zA-Z0-9][a-zA-Z0-9.-]*\z')]
    [string]$Target,
    [ValidateSet('Check','Setup','Install','Launch')]
    [string]$Action='Check',
    [ValidatePattern('^[a-zA-Z0-9_./-]+\z')]
    [string]$PiManifest
)
$ErrorActionPreference = 'Stop'
$ssh = (Get-Command ssh -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$prefix = 'export PATH="$HOME/.local/bin:$PATH"; '
if ($PiManifest -and ($Action -ne 'Install' -or !$PiManifest.StartsWith('/'))) {
    throw 'PiManifest must be an absolute path on the Pi for Install.'
}
switch ($Action) {
    'Check' {
        $command = 'uname -sm; df -h "$HOME"; if command -v lsusb >/dev/null; then lsusb -d 05ac: || echo "No Apple USB device"; fi; if command -v orchard >/dev/null; then orchard doctor; else echo "Run Setup to install Orchard CLI"; fi'
    }
    'Setup' {
        $command = 'set -e; test "$(uname -m)" = aarch64; f=$(mktemp); trap ''rm -f "$f"'' EXIT; curl -fsSL https://github.com/OrchardLinux/tools/releases/latest/download/install.sh -o "$f"; sh "$f" --cli'
    }
    'Install' {
        $source = 'omarchy-a'
        if ($PiManifest) { $source = $PiManifest }
        Write-Host "Source on Pi: $source"
        Write-Warning 'Storage changes can erase data. Back up first. Verify the iPad and storage layout in Orchard.'
        if ((Read-Host 'Type INSTALL to open the interactive installer') -cne 'INSTALL') { return }
        $command = "orchard install $source"
    }
    'Launch' { $command = 'orchard launch' }
}
# Only the validated manifest path can enter the remote command.
# Encode quotes for Windows PowerShell's legacy native argument marshalling.
$remote = $prefix + $command
if ($PSVersionTable.PSVersion.Major -lt 7 -or $PSNativeCommandArgumentPassing -eq 'Legacy') {
    $remote = $remote.Replace('"', '\"')
}
& $ssh -t -o ConnectTimeout=12 $Target $remote
if ($LASTEXITCODE -ne 0) { throw "SSH or Orchard exited with code $LASTEXITCODE." }
