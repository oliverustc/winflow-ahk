[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

$templates = @(
    @{
        Source = Join-Path $repoRoot 'config\user_config.example.ahk'
        Target = Join-Path $repoRoot 'config\user_config.local.ahk'
    },
    @{
        Source = Join-Path $repoRoot 'local\local_features.example.ahk'
        Target = Join-Path $repoRoot 'local\local_features.ahk'
    }
)

foreach ($template in $templates) {
    if (Test-Path -LiteralPath $template.Target) {
        Write-Host "SKIP: $($template.Target) already exists."
        continue
    }
    Copy-Item -LiteralPath $template.Source -Destination $template.Target
    Write-Host "CREATE: $($template.Target)"
}

Write-Host ''
Write-Host 'Initialization complete. Edit config\user_config.local.ahk, then run:'
Write-Host '  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -Mode Full'

