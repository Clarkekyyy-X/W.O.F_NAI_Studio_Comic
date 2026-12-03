<#
.SYNOPSIS
  一键重新生成代码、构建 Windows Release 并校验 PE 数据身份（适用于上游更新合入后重建）。

.EXAMPLE
  .\tool\comic\rebuild_release.ps1
  .\tool\comic\rebuild_release.ps1 -SkipTests
#>
[CmdletBinding()]
param(
  [switch]$SkipCodegen,
  [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

Push-Location $repoRoot
try {
  . (Join-Path $PSScriptRoot 'env.ps1')

  Write-Host "[1/5] 核验锁定依赖..." -ForegroundColor Cyan
  flutter pub get --enforce-lockfile
  if ($LASTEXITCODE -ne 0) { throw 'flutter pub get --enforce-lockfile 失败' }

  if (-not $SkipCodegen) {
    Write-Host "[2/5] 生成国际化与 Riverpod/Freezed 代码..." -ForegroundColor Cyan
    flutter gen-l10n
    if ($LASTEXITCODE -ne 0) { throw 'flutter gen-l10n 失败' }
    dart run tool/generate.dart
    if ($LASTEXITCODE -ne 0) { throw 'dart run tool/generate.dart 失败' }
  }

  if (-not $SkipTests) {
    Write-Host "[3/5] 运行漫画工作台测试套件..." -ForegroundColor Cyan
    flutter test --no-pub test/comic/
    if ($LASTEXITCODE -ne 0) { throw 'test/comic/ 测试未通过' }
  }

  Write-Host "[4/5] 构建 Windows Release..." -ForegroundColor Cyan
  flutter build windows --release --no-pub --no-tree-shake-icons
  if ($LASTEXITCODE -ne 0) { throw 'flutter build windows --release 失败' }

  Write-Host "[5/5] 校验 Windows PE 存储身份..." -ForegroundColor Cyan
  & (Join-Path $repoRoot 'scripts\validate_windows_data_identity.ps1')
  if ($LASTEXITCODE -ne 0) { throw 'validate_windows_data_identity.ps1 校验失败' }

  Write-Host "`n[OK] 构建与校验全部通过！可使用 .\tool\comic\deploy_to_wof.ps1 预览无损部署。" -ForegroundColor Green
} finally {
  Pop-Location
}
