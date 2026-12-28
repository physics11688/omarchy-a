# Omarchy A for Windows, in one line (PowerShell):
#   irm https://raw.githubusercontent.com/physics11688/omarchy-a/main/tools/windows/install.ps1 | iex
# Fetches the installer beside this file and runs it. ASCII only and without a
# byte order mark: "irm | iex" would run the mark as a command.
& {
    $ErrorActionPreference = 'Stop'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $base = 'https://raw.githubusercontent.com/physics11688/omarchy-a/main/tools/windows'
    $folder = Join-Path $env:LOCALAPPDATA 'OmarchyA'
    $null = New-Item -ItemType Directory -Force -Path $folder
    # Kept, so that the tablet can be started again from here without a download.
    foreach ($file in 'Install-Orchard.ps1','Build-Orchard.ps1','Start-Orchard.ps1','Orchard-Desktop.ps1','Orchard.cmd') {
        $target = Join-Path $folder $file
        Invoke-WebRequest -UseBasicParsing -Uri "$base/$file" -OutFile "$target.new"
        Move-Item -Force -LiteralPath "$target.new" -Destination $target
    }
    foreach ($file in 'omarchy-data','omarchy-wifi-add') {
        Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/physics11688/omarchy-a/main/desktop/shell/bin/$file" -OutFile (Join-Path $folder $file)
    }
    Write-Host "Omarchy A tools: $folder (open Orchard.cmd there for the window)"
    # For this one process only: the default policy runs no script file at all.
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $folder 'Install-Orchard.ps1')
}
