param(
  [string]$DataDir = "$(Resolve-Path "$PSScriptRoot\..\db")\pgdata",
  [int]$Port = 55432,
  [string]$DbName = "finance_ledger",
  [string]$Superuser = "postgres",
  [string]$SuperuserPassword = "postgres"
)

$ErrorActionPreference = "Stop"

function ExecOrThrow([string]$cmd) {
  Write-Host $cmd
  powershell -NoProfile -Command $cmd | Out-Host
  if ($LASTEXITCODE -ne 0) {
    throw "Command failed (exit code $LASTEXITCODE): $cmd"
  }
}

if (-not (Test-Path $DataDir)) {
  New-Item -ItemType Directory -Path $DataDir | Out-Null
}

if (-not (Test-Path (Join-Path $DataDir "PG_VERSION"))) {
  Write-Host "Initializing local Postgres cluster in $DataDir"
  $pwFile = Join-Path $env:TEMP "pg_pwfile_finance_ledger.txt"
  Set-Content -Path $pwFile -Value $SuperuserPassword -NoNewline
  try {
    & initdb -D $DataDir -U $Superuser -A scram-sha-256 --pwfile $pwFile | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "initdb failed (exit code $LASTEXITCODE)" }
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $pwFile
  }
}

& pg_ctl -D $DataDir status *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Host "Starting local Postgres on port $Port"
  & pg_ctl -D $DataDir -l (Join-Path $DataDir "postgres.log") -o "-p $Port" start | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "pg_ctl start failed (exit code $LASTEXITCODE)" }
}

Write-Host "Ensuring database exists: $DbName"
$env:PGHOST = "localhost"
$env:PGPORT = "$Port"
$env:PGUSER = $Superuser
$env:PGPASSWORD = $SuperuserPassword
$env:PGDATABASE = "postgres"

psql -v ON_ERROR_STOP=1 -c "SELECT 1" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "psql connectivity check failed (exit code $LASTEXITCODE)" }

$exists = psql -t -A -v ON_ERROR_STOP=1 -c "SELECT 1 FROM pg_database WHERE datname = '$DbName';"
if ($LASTEXITCODE -ne 0) { throw "psql database existence check failed (exit code $LASTEXITCODE)" }

if ($exists.Trim() -ne "1") {
  createdb $DbName | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "createdb failed (exit code $LASTEXITCODE)" }
}

Write-Host "Local Postgres ready: host=localhost port=$Port db=$DbName user=$Superuser"

