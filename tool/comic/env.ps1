# W.O.F NAI Studio (Comic Edition) — Build Toolchain Helper
# Usage:
#   . .\tool\comic\env.ps1
#   . .\tool\comic\env.ps1 -DevToolsRoot "D:\DevTools" -Check

param(
  [string]$DevToolsRoot = $env:WOF_DEVTOOLS_ROOT,
  [switch]$Check
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'

if (-not [string]::IsNullOrWhiteSpace($DevToolsRoot) -and (Test-Path $DevToolsRoot)) {
  $flutterRoot = Join-Path $DevToolsRoot 'flutter'
  $pubCache    = Join-Path $DevToolsRoot 'pub-cache'
  $nugetDir    = Join-Path $DevToolsRoot 'nuget'

  if (Test-Path $flutterRoot) { $env:FLUTTER_ROOT = $flutterRoot }
  if (Test-Path $pubCache)    { $env:PUB_CACHE    = $pubCache }

  $prepend = @(
    (Join-Path $flutterRoot 'bin'),
    (Join-Path $flutterRoot 'bin\cache\dart-sdk\bin'),
    $nugetDir
  ) | Where-Object { Test-Path $_ }

  if ($prepend.Count -gt 0) {
    $existingParts = ($env:PATH -split ';') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $filtered = $existingParts | Where-Object {
      $p = $_.TrimEnd('\')
      -not ($prepend | ForEach-Object { $_.TrimEnd('\') } | Where-Object { $_ -ieq $p })
    }
    $env:PATH = (($prepend + $filtered) -join ';')
  }
}

if ($Check) {
  Write-Host "FLUTTER_ROOT = $env:FLUTTER_ROOT"
  Write-Host "PUB_CACHE    = $env:PUB_CACHE"
  Write-Host "flutter      = $((Get-Command flutter -ErrorAction SilentlyContinue).Source)"
  Write-Host "dart         = $((Get-Command dart -ErrorAction SilentlyContinue).Source)"
  Write-Host "nuget        = $((Get-Command nuget.exe -ErrorAction SilentlyContinue).Source)"
  flutter --version
}
