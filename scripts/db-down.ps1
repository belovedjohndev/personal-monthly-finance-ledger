param(
  [string]$ComposeFile = "$(Resolve-Path "$PSScriptRoot\..\docker-compose.yml")"
)

$ErrorActionPreference = "Stop"

Write-Host "Stopping Postgres via docker compose..."
docker compose -f $ComposeFile down

