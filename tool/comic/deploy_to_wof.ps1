<#
.SYNOPSIS
  W.O.F NAI Studio 漫画工作台安全无损部署 & 一键回滚脚本（支持 v2.7.0+ Agent 增量脚本同步）。

.DESCRIPTION
  默认以 Dry-Run（只读预览）模式运行，不会对目标安装目录做任何改动。
  追加 -Apply 参数后才会实际执行部署或回滚。

  安全红线：
  1. 执行前检查 nai_launcher.exe 进程是否已关闭；
  2. 部署前校验 Release 构建产物的 Windows PE 存储身份（com.example/nai_launcher）；
  3. 仅备份并同步 Release 产出的 exe / dll / native_assets.json 与 data\ 目录；
  4. 受控增量同步仓库 tool\nai_agent\ 下的非 node_modules / 非 test / 非 package-lock.json
     脚本与内置只读技能文档至 <TargetDir>\tools\nai-agent\（按 SHA256 仅同步差异文件并同步备份，
     支持 -Rollback 一并还原，可使用 -SkipAgentSync 跳过）；
  5. 绝对不触碰 user-data\、agent-data\、tools\nai-agent\node.exe、tools\nai-agent\node_modules\、
     tools\nai-agent\package-lock.json、用户自定义技能、VC++ 运行时 DLL 与安装器元数据；
  6. 首次部署自动备份原始程序文件至 <TargetDir>\_backup_before_comic\，重复部署时保留原始备份
     并额外落盘带时间戳备份目录，支持 -Rollback -Apply 一键还原。

.EXAMPLE
  # 1. 默认只读预览（Dry-Run）
  .\tool\comic\deploy_to_wof.ps1

.EXAMPLE
  # 2. 正式执行安全无损部署（含 Agent 差异脚本同步）
  .\tool\comic\deploy_to_wof.ps1 -Apply

.EXAMPLE
  # 3. 预览回滚操作
  .\tool\comic\deploy_to_wof.ps1 -Rollback

.EXAMPLE
  # 4. 正式执行一键回滚（可通过 -BackupName 指定特定时间戳备份）
  .\tool\comic\deploy_to_wof.ps1 -Rollback -Apply
#>
[CmdletBinding()]
param(
  [string]$ReleaseDir = '',
  [string]$TargetDir = '',
  [string]$BackupName = '_backup_before_comic',
  [switch]$Apply,
  [switch]$DryRun,
  [switch]$Rollback,
  [switch]$SkipAgentSync
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
  $TargetDir = Join-Path $env:LOCALAPPDATA 'Programs\W.O.F NAI Studio'
}

$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrWhiteSpace($ReleaseDir)) {
  $ReleaseDir = Join-Path $scriptDir '..\..\build\windows\x64\runner\Release'
}

$isDryRun = $DryRun.IsPresent -or (-not $Apply.IsPresent)
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
$validatorScript = Join-Path $repoRoot 'scripts\validate_windows_data_identity.ps1'
$repoAgentDir = Join-Path $repoRoot 'tool\nai_agent'

# 顶层绝对禁止直接覆盖/删除的目录与文件（tools\ 顶层受保护，仅在受控 Agent 同步阶段按差异单文件更新）
$protectedNames = @(
  'user-data',
  'agent-data',
  'tools',
  '.studio-data-migration.lock',
  'Uninstall.exe',
  'app_files_manifest.json',
  'package-info.json',
  'SHA256SUMS.txt',
  'install_diagnostics.log',
  'CHANGELOG.md',
  'LICENSE.txt',
  'README.md',
  'README.en-US.md',
  'THIRD_PARTY_NOTICES.md',
  'concrt140.dll',
  'msvcp140.dll',
  'msvcp140_1.dll',
  'msvcp140_2.dll',
  'msvcp140_atomic_wait.dll',
  'msvcp140_codecvt_ids.dll',
  'vccorlib140.dll',
  'vcruntime140.dll',
  'vcruntime140_1.dll',
  'vcruntime140_threads.dll',
  $BackupName
)

# tools\nai-agent\ 内绝对禁止触碰/覆盖/删除的路径规则
$protectedAgentTopDirs = @('node_modules', 'test', '.runs')
$protectedAgentFiles = @('node.exe', 'NODE-LICENSE', 'package-lock.json')

function Test-IsProtectedName {
  param([string]$Name)
  foreach ($item in $protectedNames) {
    if ($Name -ieq $item) { return $true }
  }
  return $false
}

function Test-IsProtectedAgentRelPath {
  param([string]$RelPath)
  $norm = ($RelPath -replace '/', '\').TrimStart('\')
  if ([string]::IsNullOrWhiteSpace($norm) -or $norm.Contains('..')) { return $true }
  $parts = $norm.Split('\')
  if ($protectedAgentTopDirs -contains $parts[0].ToLowerInvariant()) { return $true }
  foreach ($part in $parts) {
    if ($part.ToLowerInvariant() -eq 'node_modules') { return $true }
  }
  $leaf = $parts[$parts.Length - 1]
  foreach ($pf in $protectedAgentFiles) {
    if ($leaf -ieq $pf) { return $true }
  }
  return $false
}

function Get-RepoAgentRelativeFiles {
  param([string]$Root, [string]$AgentDir)
  if (-not (Test-Path -LiteralPath $AgentDir -PathType Container)) { return @() }
  $results = @()
  $gitCmd = Get-Command 'git' -ErrorAction SilentlyContinue
  if ($gitCmd) {
    Push-Location $Root
    try {
      $tracked = @(& git ls-files -- 'tool/nai_agent' 2>$null)
      if ($LASTEXITCODE -eq 0 -and $tracked.Count -gt 0) {
        foreach ($item in $tracked) {
          if (-not $item.StartsWith('tool/nai_agent/')) { continue }
          $rel = ($item.Substring('tool/nai_agent/'.Length)) -replace '/', '\'
          if (Test-IsProtectedAgentRelPath $rel) { continue }
          $full = Join-Path $AgentDir $rel
          if (Test-Path -LiteralPath $full -PathType Leaf) {
            $results += $rel
          }
        }
        return @($results | Sort-Object -Unique)
      }
    } finally {
      Pop-Location
    }
  }
  # 兜底（无 git 时）：遍历文件系统并严格过滤排除目录与保护文件
  $prefixLen = $AgentDir.TrimEnd('\').Length + 1
  foreach ($f in Get-ChildItem -LiteralPath $AgentDir -Recurse -File) {
    $rel = $f.FullName.Substring($prefixLen)
    if (Test-IsProtectedAgentRelPath $rel) { continue }
    $results += $rel
  }
  return @($results | Sort-Object -Unique)
}

function Assert-AppNotRunning {
  param([bool]$AllowWarnOnly)
  $procs = @(Get-Process -Name 'nai_launcher' -ErrorAction SilentlyContinue)
  if ($procs.Count -gt 0) {
    $pids = ($procs | ForEach-Object { $_.Id }) -join ', '
    if ($AllowWarnOnly) {
      Write-Warning "检测到 W.O.F NAI Studio (nai_launcher.exe, PID: $pids) 正在运行！正式执行 -Apply 前请先完全退出应用（含系统托盘）。"
    } else {
      throw "检测到 nai_launcher.exe (PID: $pids) 正在运行！请先完全退出 W.O.F NAI Studio（含托盘图标）后再执行部署或回滚。"
    }
  } else {
    Write-Host "[OK] 进程检查通过：nai_launcher.exe 未在运行。" -ForegroundColor Green
  }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " W.O.F NAI Studio 漫画工作台安全部署工具" -ForegroundColor Cyan
Write-Host " 模式: $(if ($Rollback) { '一键回滚 (Rollback)' } else { '无损部署 (Deploy)' }) | $(if ($isDryRun) { '只读预览 (DRY-RUN)' } else { '正式执行 (APPLY)' })" -ForegroundColor Yellow
Write-Host "============================================================" -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
  throw "目标安装目录不存在：$TargetDir"
}
$TargetDir = (Resolve-Path -LiteralPath $TargetDir).Path
$backupDir = Join-Path $TargetDir $BackupName

Assert-AppNotRunning -AllowWarnOnly:$isDryRun

# ============================================================================
# 分支 A：一键回滚模式 (-Rollback)
# ============================================================================
if ($Rollback) {
  if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
    throw "未找到备份目录：$backupDir，无法执行回滚。"
  }

  $manifestPath = Join-Path $backupDir 'backup_manifest.json'
  $backedUpFiles = @()
  $addedFiles = @()
  $backedUpAgentFiles = @()
  $addedAgentFiles = @()
  $hasDataBackup = Test-Path -LiteralPath (Join-Path $backupDir 'data') -PathType Container

  if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $backedUpFiles = @($manifest.backedUpFiles)
    $addedFiles = @($manifest.addedFiles)
    if ($null -ne $manifest.PSObject.Properties['backedUpAgentFiles']) {
      $backedUpAgentFiles = @($manifest.backedUpAgentFiles)
    }
    if ($null -ne $manifest.PSObject.Properties['addedAgentFiles']) {
      $addedAgentFiles = @($manifest.addedAgentFiles)
    }
  } else {
    $backedUpFiles = @(Get-ChildItem -LiteralPath $backupDir -File | Where-Object { $_.Name -ne 'backup_manifest.json' } | Select-Object -ExpandProperty Name)
  }

  Write-Host "`n[回滚计划]" -ForegroundColor Cyan
  Write-Host "  备份来源       : $backupDir"
  Write-Host "  还原目标       : $TargetDir"
  Write-Host "  还原程序文件   : $($backedUpFiles.Count) 个顶层程序文件"
  Write-Host "  还原资源目录   : $(if ($hasDataBackup) { 'data\ (完整还原)' } else { '无' })"
  Write-Host "  清理新增文件   : $(if ($addedFiles.Count -gt 0) { $addedFiles -join ', ' } else { '无' })"
  Write-Host "  还原 Agent 脚本: $($backedUpAgentFiles.Count) 个$(if ($backedUpAgentFiles.Count -gt 0) { ' (' + ($backedUpAgentFiles -join ', ') + ')' } else { '' })"
  Write-Host "  清理新增 Agent : $(if ($addedAgentFiles.Count -gt 0) { $addedAgentFiles -join ', ' } else { '无' })"
  Write-Host "  严格保护不动   : user-data\, agent-data\, tools\nai-agent\node.exe, node_modules\, 用户自定义技能, VC++ CRT DLL" -ForegroundColor Green

  if ($isDryRun) {
    Write-Host "`n[DRY-RUN] 未修改任何文件。如需正式回滚，请运行：" -ForegroundColor Yellow
    Write-Host "  .\tool\comic\deploy_to_wof.ps1 -Rollback -Apply" -ForegroundColor White
    exit 0
  }

  foreach ($name in $backedUpFiles) {
    if (Test-IsProtectedName $name) { continue }
    $src = Join-Path $backupDir $name
    $dst = Join-Path $TargetDir $name
    if (Test-Path -LiteralPath $src -PathType Leaf) {
      Copy-Item -LiteralPath $src -Destination $dst -Force
    }
  }

  if ($hasDataBackup) {
    $targetData = Join-Path $TargetDir 'data'
    if (Test-Path -LiteralPath $targetData) {
      Remove-Item -LiteralPath $targetData -Recurse -Force
    }
    Copy-Item -LiteralPath (Join-Path $backupDir 'data') -Destination $targetData -Recurse -Force
  }

  foreach ($name in $addedFiles) {
    if (Test-IsProtectedName $name) { continue }
    $dst = Join-Path $TargetDir $name
    if (Test-Path -LiteralPath $dst -PathType Leaf) {
      Remove-Item -LiteralPath $dst -Force
    }
  }

  $targetAgentDir = Join-Path $TargetDir 'tools\nai-agent'
  $backupAgentDir = Join-Path $backupDir 'tools\nai-agent'
  foreach ($rel in $backedUpAgentFiles) {
    if (Test-IsProtectedAgentRelPath $rel) { continue }
    $src = Join-Path $backupAgentDir $rel
    $dst = Join-Path $targetAgentDir $rel
    if (Test-Path -LiteralPath $src -PathType Leaf) {
      $parent = Split-Path -Parent $dst
      if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
      }
      Copy-Item -LiteralPath $src -Destination $dst -Force
    }
  }

  foreach ($rel in $addedAgentFiles) {
    if (Test-IsProtectedAgentRelPath $rel) { continue }
    $dst = Join-Path $targetAgentDir $rel
    if (Test-Path -LiteralPath $dst -PathType Leaf) {
      Remove-Item -LiteralPath $dst -Force
    }
  }

  Write-Host "`n[OK] 已从 $backupDir 成功回滚 W.O.F NAI Studio！原始备份目录仍保留以备复用。" -ForegroundColor Green
  exit 0
}

# ============================================================================
# 分支 B：安全无损部署模式 (Deploy)
# ============================================================================
if (-not (Test-Path -LiteralPath $ReleaseDir -PathType Container)) {
  throw "Release 构建目录不存在：$ReleaseDir。请先运行 flutter build windows --release --no-tree-shake-icons。"
}
$ReleaseDir = (Resolve-Path -LiteralPath $ReleaseDir).Path

$releaseExe = Join-Path $ReleaseDir 'nai_launcher.exe'
$releaseAppSo = Join-Path $ReleaseDir 'data\app.so'
$releaseStickers = Join-Path $ReleaseDir 'data\flutter_assets\assets\comic_stickers\manifest.json'
if (-not (Test-Path -LiteralPath $releaseExe -PathType Leaf) -or
    -not (Test-Path -LiteralPath $releaseAppSo -PathType Leaf)) {
  throw "Release 产物不完整（缺少 nai_launcher.exe 或 data\app.so）：$ReleaseDir"
}
if (-not (Test-Path -LiteralPath $releaseStickers -PathType Leaf)) {
  throw "Release 产物中缺少漫画贴纸清单（$releaseStickers），请重新构建。"
}
if (-not (Test-Path -LiteralPath (Join-Path $TargetDir 'nai_launcher.exe') -PathType Leaf)) {
  throw "目标目录中未找到 nai_launcher.exe，请确认 TargetDir 是否为有效的 W.O.F NAI Studio 安装目录：$TargetDir"
}

if (Test-Path -LiteralPath $validatorScript -PathType Leaf) {
  Write-Host "`n[校验] 验证 Release 可执行文件 Windows 数据存储身份..." -ForegroundColor Cyan
  & $validatorScript -ExecutablePath $releaseExe | Out-Host
  if ($LASTEXITCODE -ne 0) {
    throw "Windows 数据存储身份校验失败，已中止部署以防数据目录漂移！"
  }
}

# 收集待同步的 Release 顶层文件（仅 exe / dll / native_assets.json，过滤保护名单）
$syncFiles = @(Get-ChildItem -LiteralPath $ReleaseDir -File | Where-Object {
  ($_.Extension -in @('.exe', '.dll') -or $_.Name -ieq 'native_assets.json') -and
  (-not (Test-IsProtectedName $_.Name))
} | Sort-Object Name)

$overwriteFiles = @()
$newFiles = @()
foreach ($file in $syncFiles) {
  if (Test-Path -LiteralPath (Join-Path $TargetDir $file.Name) -PathType Leaf) {
    $overwriteFiles += $file.Name
  } else {
    $newFiles += $file.Name
  }
}

# 受控收集 tool\nai_agent\ 差异文件（仅 SHA256 不同或新增的脚本/内置只读技能文档，绝不碰 node.exe/node_modules/package-lock.json/自定义技能）
$targetAgentDir = Join-Path $TargetDir 'tools\nai-agent'
$agentChangedFiles = @()
$agentNewFiles = @()
$agentUnchangedCount = 0
$agentSyncActive = (-not $SkipAgentSync.IsPresent) -and
                   (Test-Path -LiteralPath $repoAgentDir -PathType Container) -and
                   (Test-Path -LiteralPath $targetAgentDir -PathType Container)

if ($agentSyncActive) {
  $candidateAgentRels = Get-RepoAgentRelativeFiles -Root $repoRoot -AgentDir $repoAgentDir
  foreach ($rel in $candidateAgentRels) {
    $srcPath = Join-Path $repoAgentDir $rel
    $dstPath = Join-Path $targetAgentDir $rel
    if (Test-Path -LiteralPath $dstPath -PathType Leaf) {
      $srcHash = (Get-FileHash -LiteralPath $srcPath -Algorithm SHA256).Hash
      $dstHash = (Get-FileHash -LiteralPath $dstPath -Algorithm SHA256).Hash
      if ($srcHash -ne $dstHash) {
        $agentChangedFiles += $rel
      } else {
        $agentUnchangedCount++
      }
    } else {
      $agentNewFiles += $rel
    }
  }
}

$preservedPresent = @(Get-ChildItem -LiteralPath $TargetDir -Force | Where-Object {
  Test-IsProtectedName $_.Name
} | Select-Object -ExpandProperty Name | Sort-Object)

$effectiveBackupDir = $backupDir
$redeployNote = ""
if (Test-Path -LiteralPath $backupDir -PathType Container) {
  $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
  $effectiveBackupDir = Join-Path $TargetDir "${BackupName}_${stamp}"
  $redeployNote = "（检测到已有原始备份 $BackupName，将保留原始备份不变，本次额外备份至 $(Split-Path $effectiveBackupDir -Leaf)）"
}

Write-Host "`n[部署计划摘要]" -ForegroundColor Cyan
Write-Host "  Release 源目录 : $ReleaseDir"
Write-Host "  目标安装目录   : $TargetDir"
Write-Host "  备份输出目录   : $effectiveBackupDir $redeployNote"
Write-Host "  覆盖程序文件   : $($overwriteFiles.Count) 个（nai_launcher.exe + 插件/引擎 DLL）"
Write-Host "  新增程序文件   : $(if ($newFiles.Count -gt 0) { $newFiles -join ', ' } else { '无' })"
Write-Host "  替换资源目录   : data\（含 app.so、icudtl.dat、flutter_assets 及漫画贴纸/字体与词库 DB）"
if ($SkipAgentSync.IsPresent) {
  Write-Host "  Agent 增量同步 : 已通过 -SkipAgentSync 跳过" -ForegroundColor DarkGray
} elseif (-not $agentSyncActive) {
  Write-Host "  Agent 增量同步 : 目标未检测到 tools\nai-agent\，已跳过" -ForegroundColor DarkGray
} else {
  Write-Host "  Agent 增量同步 : 更新 $($agentChangedFiles.Count) 个 / 新增 $($agentNewFiles.Count) 个（$agentUnchangedCount 个一致无需改动）" -ForegroundColor Cyan
  foreach ($rel in $agentChangedFiles) {
    Write-Host "    [UPDATE] tools\nai-agent\$rel" -ForegroundColor Yellow
  }
  foreach ($rel in $agentNewFiles) {
    Write-Host "    [ADD]    tools\nai-agent\$rel" -ForegroundColor Green
  }
}
Write-Host "  严格保留不动   : $($preservedPresent -join ', ')" -ForegroundColor Green
Write-Host "  Agent 保护红线 : tools\nai-agent\node.exe, NODE-LICENSE, node_modules\, package-lock.json 与用户自定义技能绝不触碰" -ForegroundColor Green

if ($isDryRun) {
  Write-Host "`n[DRY-RUN] 预览结束，未对 $TargetDir 做任何写入。" -ForegroundColor Yellow
  Write-Host "如需正式执行安全无损部署，请关闭 W.O.F NAI Studio 后运行：" -ForegroundColor Yellow
  Write-Host "  .\tool\comic\deploy_to_wof.ps1 -Apply" -ForegroundColor White
  exit 0
}

# 1. 备份旧程序文件、旧 data\ 与待覆盖的 Agent 脚本
Write-Host "`n[1/4] 正在备份原有程序文件与待更新 Agent 脚本至 $effectiveBackupDir ..." -ForegroundColor Cyan
New-Item -ItemType Directory -Path $effectiveBackupDir -Force | Out-Null

foreach ($name in $overwriteFiles) {
  Copy-Item -LiteralPath (Join-Path $TargetDir $name) -Destination (Join-Path $effectiveBackupDir $name) -Force
}

$targetDataDir = Join-Path $TargetDir 'data'
if (Test-Path -LiteralPath $targetDataDir -PathType Container) {
  Copy-Item -LiteralPath $targetDataDir -Destination (Join-Path $effectiveBackupDir 'data') -Recurse -Force
}

$backupAgentDir = Join-Path $effectiveBackupDir 'tools\nai-agent'
foreach ($rel in $agentChangedFiles) {
  $src = Join-Path $targetAgentDir $rel
  $dst = Join-Path $backupAgentDir $rel
  $parent = Split-Path -Parent $dst
  if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
  }
  Copy-Item -LiteralPath $src -Destination $dst -Force
}

$manifestObj = [ordered]@{
  createdAt = (Get-Date).ToString('o')
  sourceReleaseDir = $ReleaseDir
  targetDir = $TargetDir
  backedUpFiles = $overwriteFiles
  addedFiles = $newFiles
  backedUpDataDir = (Test-Path -LiteralPath (Join-Path $effectiveBackupDir 'data') -PathType Container)
  backedUpAgentFiles = $agentChangedFiles
  addedAgentFiles = $agentNewFiles
}
$manifestObj | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $effectiveBackupDir 'backup_manifest.json') -Encoding UTF8

# 2. 同步新 Release 顶层 exe / dll / native_assets.json
Write-Host "[2/4] 正在同步 $($syncFiles.Count) 个 Release 程序文件..." -ForegroundColor Cyan
foreach ($file in $syncFiles) {
  Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $TargetDir $file.Name) -Force
}

# 3. 原子替换 data\ 目录（先拷到 data._comic_new 再切换，降低中断风险）
Write-Host "[3/4] 正在更新 data\ 资产目录..." -ForegroundColor Cyan
$stagingData = Join-Path $TargetDir 'data._comic_new'
if (Test-Path -LiteralPath $stagingData) {
  Remove-Item -LiteralPath $stagingData -Recurse -Force
}
Copy-Item -LiteralPath (Join-Path $ReleaseDir 'data') -Destination $stagingData -Recurse -Force
if (Test-Path -LiteralPath $targetDataDir) {
  Remove-Item -LiteralPath $targetDataDir -Recurse -Force
}
Rename-Item -LiteralPath $stagingData -NewName 'data'

# 4. 受控增量同步 Agent 差异脚本与内置技能文档
$agentSyncTotal = $agentChangedFiles.Count + $agentNewFiles.Count
if ($agentSyncActive -and $agentSyncTotal -gt 0) {
  Write-Host "[4/4] 正在增量同步 $agentSyncTotal 个 Agent 脚本/内置技能文档..." -ForegroundColor Cyan
  foreach ($rel in @($agentChangedFiles + $agentNewFiles)) {
    if (Test-IsProtectedAgentRelPath $rel) { continue }
    $src = Join-Path $repoAgentDir $rel
    $dst = Join-Path $targetAgentDir $rel
    $parent = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
      New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $src -Destination $dst -Force
  }
} else {
  Write-Host "[4/4] Agent 脚本无需同步（已全部一致或已跳过）。" -ForegroundColor DarkGray
}

Write-Host "`n[OK] 无损部署完成！" -ForegroundColor Green
Write-Host "  - user-data\、agent-data\、tools\nai-agent\node.exe、node_modules\、用户自定义技能与 VC++ CRT 均保持原样未动。" -ForegroundColor Green
Write-Host "  - 如需回滚至本次部署前版本，运行：.\tool\comic\deploy_to_wof.ps1 -Rollback -BackupName $(Split-Path $effectiveBackupDir -Leaf) -Apply" -ForegroundColor Cyan
