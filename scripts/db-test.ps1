param(
  [string]$TestsDir = "$(Resolve-Path "$PSScriptRoot\..\db\tests")"
)

$ErrorActionPreference = "Stop"

Write-Host "Running DB tests from: $TestsDir"

$files = Get-ChildItem -Path $TestsDir -Filter "*.sql" | Sort-Object Name
if ($files.Count -eq 0) {
  throw "No test files found in $TestsDir"
}

foreach ($f in $files) {
  Write-Host "==> $($f.Name)"
  psql -v ON_ERROR_STOP=1 -f $f.FullName
  if ($LASTEXITCODE -ne 0) {
    throw "psql failed running test $($f.Name) (exit code $LASTEXITCODE)"
  }
}

Write-Host "DB tests completed."

