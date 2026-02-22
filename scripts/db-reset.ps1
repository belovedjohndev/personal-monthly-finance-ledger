param(
  [string]$ComposeFile = "$(Resolve-Path "$PSScriptRoot\..\docker-compose.yml")"
)

$ErrorActionPreference = "Stop"

Write-Host "Resetting database state (DESTRUCTIVE): docker volume + local cluster dir"

try {
  docker compose -f $ComposeFile down -v
} catch {
  # ignore if docker isn't available
}

$localDataDir = "$(Resolve-Path "$PSScriptRoot\..\db")\pgdata"
if (Test-Path $localDataDir) {
  Write-Host "Removing local data dir: $localDataDir"
  Remove-Item -Recurse -Force $localDataDir
}

Write-Host "Reset complete."

