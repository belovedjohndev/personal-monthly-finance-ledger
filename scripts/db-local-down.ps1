param(
  [string]$DataDir = "$(Resolve-Path "$PSScriptRoot\..\db")\pgdata"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $DataDir)) {
  Write-Host "No local cluster found at $DataDir"
  exit 0
}

& pg_ctl -D $DataDir status *> $null
if ($LASTEXITCODE -eq 0) {
  Write-Host "Stopping local Postgres..."
  & pg_ctl -D $DataDir stop -m fast | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "pg_ctl stop failed (exit code $LASTEXITCODE)" }
} else {
  Write-Host "Local Postgres is not running."
}

