$ErrorActionPreference = "Stop"

$codexHome = Join-Path $env:USERPROFILE ".codex"
$stateDb = Join-Path $codexHome "state_5.sqlite"
$logsDb = Join-Path $codexHome "logs_2.sqlite"
$globalState = Join-Path $codexHome ".codex-global-state.json"
$sessionsDir = Join-Path $codexHome "sessions"
$stateDbLastWriteEpoch = 0

$pythonCommand = Get-Command python -ErrorAction SilentlyContinue
$pythonExe = $null
$pythonArgs = @("-")
if ($pythonCommand) {
    $pythonExe = $pythonCommand.Source
} else {
    $pyCommand = Get-Command py -ErrorAction SilentlyContinue
    if ($pyCommand) {
        $pythonExe = $pyCommand.Source
        $pythonArgs = @("-3", "-")
    }
}

function Invoke-PythonStdin($Script) {
    $Script | & $pythonExe @pythonArgs
}

function Write-Section($Name) {
    Write-Host ""
    Write-Host "== $Name ==" -ForegroundColor Cyan
}

function Test-Exists($Path, $Label) {
    if (Test-Path $Path) {
        Write-Host "$Label found: $Path"
        return $true
    }
    Write-Host "$Label missing: $Path" -ForegroundColor Yellow
    return $false
}

Write-Section "Codex Processes"
$processes = Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -match '^(Codex|codex)$'
}
if ($processes) {
    $processes | Select-Object Id, ProcessName, Path | Format-Table -AutoSize
} else {
    Write-Host "No Codex processes are running."
}

Write-Section "Files"
$hasSessions = Test-Exists $sessionsDir "sessions directory"
$hasState = Test-Exists $stateDb "state DB"
$hasLogs = Test-Exists $logsDb "logs DB"
$hasGlobalState = Test-Exists $globalState "global state"
if ($pythonExe) {
    Write-Host "python found: $pythonExe $($pythonArgs -join ' ')"
} else {
    Write-Host "python missing: install Python 3 or make py/python available for SQLite and JSON checks." -ForegroundColor Yellow
}

if ($hasSessions) {
    $sessionCount = (Get-ChildItem $sessionsDir -Recurse -File -Filter "*.jsonl" -ErrorAction SilentlyContinue | Measure-Object).Count
    Write-Host "session_jsonl_count=$sessionCount"
} else {
    $sessionCount = 0
}

Write-Section "State DB"
if ($hasState -and $pythonExe) {
    $stateDbLastWriteEpoch = [int][DateTimeOffset]::new((Get-Item -LiteralPath $stateDb).LastWriteTime).ToUnixTimeSeconds()
    $stateScript = @"
import sqlite3, os, json
p = r"$stateDb"
result = {"ok": False}
try:
    con = sqlite3.connect(p)
    con.row_factory = sqlite3.Row
    result["integrity"] = con.execute("pragma integrity_check").fetchone()[0]
    tables = [r[0] for r in con.execute("select name from sqlite_master where type='table'").fetchall()]
    result["tables"] = tables
    if "threads" in tables:
        result["threads_total"] = con.execute("select count(*) from threads").fetchone()[0]
        result["threads_active"] = con.execute("select count(*) from threads where archived=0").fetchone()[0]
        result["threads_active_user"] = con.execute("select count(*) from threads where archived=0 and has_user_event=1").fetchone()[0]
        result["threads_missing_rollout"] = con.execute("select count(*) from threads where rollout_path='' or rollout_path is null").fetchone()[0]
    if "backfill_state" in tables:
        result["backfill_state"] = [dict(r) for r in con.execute("select * from backfill_state").fetchall()]
    result["ok"] = True
except Exception as e:
    result["error"] = repr(e)
finally:
    try:
        con.close()
    except Exception:
        pass
print(json.dumps(result, ensure_ascii=False))
"@
    $stateJson = Invoke-PythonStdin $stateScript
    Write-Host $stateJson
    $state = $stateJson | ConvertFrom-Json
} elseif ($hasState) {
    Write-Host "Skipped state DB inspection because Python 3 is not available." -ForegroundColor Yellow
    $state = $null
} else {
    $state = $null
}

Write-Section "Global State"
if ($hasGlobalState -and $pythonExe) {
    $globalScript = @"
import json, os
p = r"$globalState"
keys = [
  "local-projects",
  "thread-project-assignments",
  "project-writable-roots",
  "sidebar-project-thread-orders",
  "project-order",
  "electron-saved-workspace-roots",
  "thread-workspace-root-hints",
  "projectless-thread-ids",
]
data = json.load(open(p, encoding="utf-8"))
out = {}
for k in keys:
    v = data.get(k)
    out[k] = None if v is None else len(v) if hasattr(v, "__len__") else v
print(json.dumps(out, ensure_ascii=False))
"@
    $globalJson = Invoke-PythonStdin $globalScript
    Write-Host $globalJson
    $global = $globalJson | ConvertFrom-Json
} elseif ($hasGlobalState) {
    Write-Host "Skipped global state inspection because Python 3 is not available." -ForegroundColor Yellow
    $global = $null
} else {
    $global = $null
}

Write-Section "Recent State DB Warnings"
if ($hasLogs -and $pythonExe) {
    $logScript = @"
import sqlite3, os, json, time
p = r"$logsDb"
state_db_last_write_epoch = int($stateDbLastWriteEpoch)
out = {"state_db_discrepancy_count_24h": 0, "recent": []}
try:
    con = sqlite3.connect(p)
    con.row_factory = sqlite3.Row
    cutoff = max(int(time.time()) - 86400, state_db_last_write_epoch)
    rows = con.execute("""
      select ts, level, target, coalesce(feedback_log_body,'') body, file, line
      from logs
      where ts > ?
        and level in ('WARN','ERROR')
        and (target='codex_rollout::state_db' or file='rollout\\src\\state_db.rs')
      order by ts desc, ts_nanos desc
      limit 20
    """, (cutoff,)).fetchall()
    out["state_db_discrepancy_count_24h"] = len(rows)
    out["recent"] = [
      {
        "ts": r["ts"],
        "level": r["level"],
        "target": r["target"],
        "message": r["body"][:240],
        "file": r["file"],
        "line": r["line"],
      }
      for r in rows[:5]
    ]
finally:
    try:
        con.close()
    except Exception:
        pass
print(json.dumps(out, ensure_ascii=False))
"@
    $logJson = Invoke-PythonStdin $logScript
    Write-Host $logJson
    $logs = $logJson | ConvertFrom-Json
} elseif ($hasLogs) {
    Write-Host "Skipped log inspection because Python 3 is not available." -ForegroundColor Yellow
    $logs = $null
} else {
    $logs = $null
}

Write-Section "Recommendation"
$needsStateReset = $false
$needsSidebarRecovery = $false

if ($sessionCount -eq 0) {
    Write-Host "No session files were found. This may not be a sidebar/index-only issue." -ForegroundColor Yellow
} elseif ($state -eq $null) {
    $needsStateReset = $true
} else {
    if ($state.integrity -and $state.integrity -ne "ok") {
        Write-Host "State DB integrity is not ok." -ForegroundColor Yellow
        $needsStateReset = $true
    }
    if ($logs -and $logs.state_db_discrepancy_count_24h -gt 0) {
        Write-Host "Recent state DB discrepancy warnings were found." -ForegroundColor Yellow
        $needsStateReset = $true
    }
}

if ($global -ne $null) {
    if ($global.'local-projects' -eq $null -or $global.'local-projects' -eq 0 -or
        $global.'thread-project-assignments' -eq $null -or $global.'thread-project-assignments' -eq 0) {
        $needsSidebarRecovery = $true
    }
}

if ($needsStateReset) {
    Write-Host "Recommended next step: close Codex, then run scripts\reset_state_db.ps1." -ForegroundColor Green
} elseif ($needsSidebarRecovery) {
    Write-Host "Recommended next step: run sidebar/project mapping recovery in dry-run, then apply after closing Codex." -ForegroundColor Green
} elseif (-not $pythonExe -and ($hasState -or $hasLogs -or $hasGlobalState)) {
    Write-Host "Recommended next step: install Python 3, then rerun this diagnostic for DB and project mapping checks." -ForegroundColor Green
} elseif ($sessionCount -gt 0) {
    Write-Host "No obvious local index failure was detected. If the UI is still empty, inspect renderer/app-server logs and current filters." -ForegroundColor Green
}
