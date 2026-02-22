param(
  [string]$MigrationsDir = "$(Resolve-Path "$PSScriptRoot\..\db\migrations")"
)

$ErrorActionPreference = "Stop"

Write-Host "Applying migrations from: $MigrationsDir"

$files = Get-ChildItem -Path $MigrationsDir -Filter "*.sql" | Sort-Object Name
if ($files.Count -eq 0) {
  throw "No migration files found in $MigrationsDir"
}

foreach ($f in $files) {
  Write-Host "==> $($f.Name)"
  psql -v ON_ERROR_STOP=1 -f $f.FullName
  if ($LASTEXITCODE -ne 0) {
    throw "psql failed applying migration $($f.Name) (exit code $LASTEXITCODE)"
  }
}

Write-Host "Migrations applied."

