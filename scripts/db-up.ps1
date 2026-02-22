param(
  [string]$ComposeFile = "$(Resolve-Path "$PSScriptRoot\..\docker-compose.yml")"
)

$ErrorActionPreference = "Stop"

Write-Host "Starting Postgres..."

try {
  Write-Host "Attempting docker compose..."
  docker compose -f $ComposeFile up -d
  if ($LASTEXITCODE -ne 0) { throw "docker compose up failed (exit code $LASTEXITCODE)" }

  Write-Host "docker compose status:"
  docker compose -f $ComposeFile ps
  if ($LASTEXITCODE -ne 0) { throw "docker compose ps failed (exit code $LASTEXITCODE)" }
} catch {
  Write-Host "Docker engine not available; falling back to local Postgres cluster."
  & "$PSScriptRoot\db-local-up.ps1"
  if ($LASTEXITCODE -ne 0) { throw "Local Postgres startup failed (exit code $LASTEXITCODE)" }
}

# Wait until the server is ready to accept connections
$hostName = $(if ($env:PGHOST) { $env:PGHOST } else { "localhost" })
$port = $(if ($env:PGPORT) { [int]$env:PGPORT } else { 55432 })
$user = $(if ($env:PGUSER) { $env:PGUSER } else { "postgres" })
$db = $(if ($env:PGDATABASE) { $env:PGDATABASE } else { "finance_ledger" })

Write-Host "Waiting for Postgres readiness at $hostName`:$port (db=$db user=$user)..."
for ($i = 0; $i -lt 60; $i++) {
  & pg_isready -h $hostName -p $port -U $user -d $db *> $null
  if ($LASTEXITCODE -eq 0) {
    Write-Host "Postgres is ready."
    exit 0
  }
  Start-Sleep -Seconds 1
}

throw "Postgres did not become ready within timeout (host=$hostName port=$port db=$db user=$user)"

