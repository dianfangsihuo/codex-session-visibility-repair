$ErrorActionPreference = "Stop"

function Stop-WithMessage($Message) {
    Write-Host ""
    Write-Host $Message -ForegroundColor Red
    exit 1
}

$codexHome = Join-Path $env:USERPROFILE ".codex"
$stateDb = Join-Path $codexHome "state_5.sqlite"
$globalState = Join-Path $codexHome ".codex-global-state.json"
$sessionIndex = Join-Path $codexHome "session_index.jsonl"
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupDir = Join-Path $codexHome "backups\state-db-rebuild-$timestamp"

$running = Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -match '^(Codex|codex)$'
}

if ($running) {
    Write-Host "Codex is still running:" -ForegroundColor Yellow
    $running | Select-Object Id, ProcessName, Path | Format-Table -AutoSize
    Stop-WithMessage "Close Codex completely first: File > Exit, then run this script again."
}

if (-not (Test-Path $codexHome)) {
    Stop-WithMessage "Codex home was not found: $codexHome"
}

if (-not (Test-Path $stateDb)) {
    Stop-WithMessage "State DB was not found: $stateDb"
}

New-Item -ItemType Directory -Force $backupDir | Out-Null
Write-Host "Backup folder: $backupDir"

$filesToBackup = @(
    $stateDb,
    "$stateDb-wal",
    "$stateDb-shm",
    $globalState,
    $sessionIndex
)

foreach ($path in $filesToBackup) {
    if (Test-Path $path) {
        Copy-Item -LiteralPath $path -Destination $backupDir -Force
    }
}

foreach ($path in @($stateDb, "$stateDb-wal", "$stateDb-shm")) {
    if (Test-Path $path) {
        $leaf = Split-Path $path -Leaf
        Move-Item -LiteralPath $path -Destination (Join-Path $backupDir "$leaf.moved") -Force
        Write-Host "Moved $leaf out of the way."
    }
}

Write-Host ""
Write-Host "Done. Reopen Codex Desktop and wait 30-90 seconds for it to rebuild state_5.sqlite from saved sessions." -ForegroundColor Green
Write-Host "If projects still show no chats after the rebuild, close Codex and repair sidebar project mappings."
Write-Host "Rollback backup: $backupDir"
