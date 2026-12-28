[CmdletBinding()]
param(
    [ValidateRange(1,9223372036854775807)][long]$RunId,
    [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*@[a-zA-Z0-9][a-zA-Z0-9.-]*\z')]
    [string]$Target,
    [switch]$Recovery
)
$ErrorActionPreference = 'Stop'
$repo = 'physics11688/omarchy-a'
$branch = 'main'
$resuming = $PSBoundParameters.ContainsKey('RunId')
$gh = (Get-Command gh -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
function Invoke-OrchardGitHub {
    & $gh @args
    if ($LASTEXITCODE -ne 0) { throw "GitHub CLI failed ($LASTEXITCODE). Check gh auth status and repository Actions permissions." }
}
if (!$RunId) {
    $response = Invoke-OrchardGitHub api --hostname github.com -X POST "repos/$repo/actions/workflows/build.yml/dispatches" -H 'X-GitHub-Api-Version: 2026-03-10' -f "ref=$branch" -f 'inputs[hardware_tag]=dev' -F 'inputs[dev]=false'
    $RunId = ($response | ConvertFrom-Json).workflow_run_id
    if (!$RunId) { throw 'Missing workflow run ID. Check Actions before starting another build.' }
}
Write-Host "https://github.com/$repo/actions/runs/$RunId"
Write-Host "Resume with -RunId $RunId"
$info = Invoke-OrchardGitHub api --hostname github.com "repos/$repo/actions/runs/$RunId" | ConvertFrom-Json
$legacyRun = $resuming -and $info.head_branch -ceq 'fix/shell-recovery'
if ((!$legacyRun -and $info.head_branch -cne $branch) -or $info.event -ne 'workflow_dispatch' -or $info.path -ne '.github/workflows/build.yml') {
    throw 'Unexpected workflow, event or branch.'
}
if ($legacyRun) { Write-Warning 'Resuming a pre-merge build from fix/shell-recovery.' }
Write-Host "Commit $($info.head_sha)"
if ($info.status -ne 'completed') {
    Invoke-OrchardGitHub run watch $RunId -R "github.com/$repo" --interval 20 --exit-status
} elseif ($info.conclusion -ne 'success') {
    throw "Build ended with $($info.conclusion)."
}
$folder = "orchard-arm64-$RunId"
$outDir = Join-Path (Get-Location).Path $folder
$stage = "$outDir-$([guid]::NewGuid().ToString('N'))"
if (Test-Path -LiteralPath $outDir) { throw "Destination already exists. Use a new working directory to download again: $outDir" }
Invoke-OrchardGitHub run download $RunId -R "github.com/$repo" -n omarchy-release-aarch64 -D $stage
foreach ($file in 'index.toml','release.toml','root.blocks.zst','root.map.json','logo.bin','build-receipt.json','rootfs.json') {
    $item = Get-Item -LiteralPath (Join-Path $stage $file)
    if ($item.PSIsContainer -or !$item.Length) { throw "Invalid artifact file: $file" }
}
$artifacts = Invoke-OrchardGitHub api --hostname github.com "repos/$repo/actions/runs/$RunId/artifacts?per_page=100" | ConvertFrom-Json
if ($Recovery -or !$resuming -or ($artifacts.artifacts.name -contains 'omarchy-recovery-aarch64')) {
    $backup = Join-Path $stage 'recovery'
    Invoke-OrchardGitHub run download $RunId -R "github.com/$repo" -n omarchy-recovery-aarch64 -D $backup
    $meta = Get-Content -Raw -LiteralPath (Join-Path $backup 'package.json') | ConvertFrom-Json
    if ($meta.name -cne 'omarchy-a' -or $meta.architecture -cne 'aarch64' -or
        $meta.file -cnotmatch '^omarchy-a-[A-Za-z0-9._+-]+-aarch64\.pkg\.tar\.zst$') {
        throw 'Unexpected recovery package.'
    }
    $package = Join-Path $backup $meta.file
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $package).Hash -ne $meta.sha256) {
        throw 'Recovery package checksum mismatch.'
    }
}
Move-Item -LiteralPath $stage -Destination $outDir
Write-Host "Downloaded: $outDir"
Write-Host "Install from this PC: .\Install-Orchard.ps1 -Manifest `"$(Join-Path $outDir 'release.toml')`""
if ($Target) {
    $remote = & ssh $Target 'mktemp -d ~/orchard-arm64.XXXXXXXX'
    if ($LASTEXITCODE -ne 0 -or $remote -is [array] -or $remote -notmatch '^/[a-zA-Z0-9_./-]+/orchard-arm64\.[a-zA-Z0-9]+$') { throw 'Could not create a private Pi staging directory.' }
    & scp -r $outDir "${Target}:$remote/"
    if ($LASTEXITCODE -ne 0) { throw "Copy failed. Incomplete Pi directory: $remote" }
    Write-Host ".\Start-Orchard.ps1 -Target $Target -Action Install -PiManifest $remote/$folder/release.toml"
}
