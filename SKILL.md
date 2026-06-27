---
name: codex-session-visibility-repair
description: Diagnose and repair Codex Desktop local session visibility failures on Windows. Use when Codex projects or sidebar show "No chats"/"暂无对话", chats appear briefly after startup then disappear, project groups exist but sessions are invisible, local session files still exist, logs mention "state db discrepancy", "thread/list", or "read_repair_rollout_path", or the user asks to recover missing Codex conversations/projects without deleting data.
---

# Codex Session Visibility Repair

## Core Diagnosis

Treat this as a local index/display problem until proven otherwise. The chats are usually still present in `~\.codex\sessions`; the broken parts are commonly:

- `state_5.sqlite`: thread list/index state. If this is stale or inconsistent, chats can flash briefly then disappear after `thread/list` refreshes.
- `.codex-global-state.json`: project registry/sidebar mapping. If this is missing new keys, projects show `No chats` even though the thread DB is healthy.

Never start by deleting sessions. Back up before moving or repairing any Codex state file.

## Fast Triage

Use PowerShell. Prefer `pwsh -NoLogo -NoProfile -Command ...`.

Start with the bundled diagnostic script when available. If the skill is installed in the standard Codex skills folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
& "$env:USERPROFILE\.codex\skills\codex-session-visibility-repair\scripts\diagnose_visibility.ps1"
```

If working from a cloned repository or a copied project folder, run the script from that folder instead:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\diagnose_visibility.ps1
```

Use the script output to decide whether to reset the state DB, repair sidebar mappings, or investigate a different cause.

The diagnostic script uses Python 3 for SQLite and JSON inspection. If Python is missing, install it or use a Codex environment where `python` or `py -3` is available, then rerun the diagnostic before applying a repair.

Manual checks, if the script is unavailable:

1. Confirm session files exist:

```powershell
Get-ChildItem "$env:USERPROFILE\.codex\sessions" -Recurse -File -Filter "*.jsonl" |
  Measure-Object | Select-Object -ExpandProperty Count
```

2. Check state DB health and counts:

```powershell
@'
import sqlite3, os
p=os.path.expanduser(r'~/.codex/state_5.sqlite')
con=sqlite3.connect(p)
print('integrity=', con.execute('pragma integrity_check').fetchone()[0])
for table in ['threads','backfill_state']:
    try:
        print(table, con.execute(f'select count(*) from {table}').fetchone()[0])
    except Exception as e:
        print(table, 'ERR', e)
for r in con.execute('select * from backfill_state'):
    print('backfill_state=', r)
con.close()
'@ | python -
```

3. Check project registry keys:

```powershell
@'
import json, os
p=os.path.expanduser(r'~/.codex/.codex-global-state.json')
data=json.load(open(p, encoding='utf-8'))
for k in ['local-projects','thread-project-assignments','project-writable-roots',
          'sidebar-project-thread-orders','project-order','electron-saved-workspace-roots']:
    v=data.get(k)
    print(k, 'MISSING' if v is None else f'{type(v).__name__} {len(v) if hasattr(v, "__len__") else v}')
'@ | python -
```

4. Search logs for the flash-then-disappear failure:

```powershell
@'
import sqlite3, os, datetime
p=os.path.expanduser(r'~/.codex/logs_2.sqlite')
con=sqlite3.connect(p)
q = """
select ts, level, target, coalesce(feedback_log_body,'') body, file, line
from logs
where target='codex_rollout::state_db'
  and level in ('WARN','ERROR')
order by ts desc limit 30
"""
for ts, level, target, body, file, line in con.execute(q):
    print(datetime.datetime.fromtimestamp(ts).strftime('%Y-%m-%d %H:%M:%S'), level, target, file, line)
    print(body[:500].replace('\n',' '))
con.close()
'@ | python -
```

## Repair Decision Tree

If `state_5.sqlite` integrity fails, `thread/list` logs show `state db discrepancy`, or chats flash then disappear:

1. Close Codex Desktop completely with `File > Exit`.
2. Run `scripts/reset_state_db.ps1`.
3. Reopen Codex and wait 30-90 seconds for `state_5.sqlite` to rebuild from saved rollouts/sessions.
4. If projects still show empty after rebuild, close Codex and repair project mappings.

If `state_5.sqlite` is healthy but `current_local_projects` or `thread-project-assignments` is zero/missing:

1. Close Codex Desktop completely.
2. Run a sidebar/project mapping recovery tool in dry-run first.
3. Apply only if counts look reasonable.

If both are broken:

1. Reset `state_5.sqlite` first.
2. Reopen Codex and let it rebuild.
3. Close Codex.
4. Apply sidebar/project mapping recovery.

## State DB Reset

Use the bundled script from the installed skill:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
& "$env:USERPROFILE\.codex\skills\codex-session-visibility-repair\scripts\reset_state_db.ps1"
```

Or, from a cloned repository/copy:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\reset_state_db.ps1
```

The script:

- refuses to run while Codex is open;
- backs up `state_5.sqlite`, `state_5.sqlite-wal`, `state_5.sqlite-shm`, `.codex-global-state.json`, and `session_index.jsonl`;
- moves only the state DB files out of the way;
- does not delete session transcripts.

Expected result: Codex recreates `state_5.sqlite` on next launch. This fixes the "sessions flash then disappear" class of bug.

After reopening Codex, run `diagnose_visibility.ps1` again if the UI still looks wrong. If the state DB warnings are gone but project groups remain empty, proceed to sidebar mapping recovery.

## Sidebar Mapping Recovery

When the state DB is healthy but projects still show `No chats`, use the community-style Windows sidebar recovery flow:

```powershell
cd "<recovery-repo>"
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\codex-sidebar-recovery.ps1
.\scripts\codex-sidebar-recovery.ps1 -Apply -WaitForExit
```

Good dry-run signs:

- `sqlite_integrity: ok`
- `threads_total` and `threads_active` are greater than zero
- `recoverable_projects` is greater than zero
- project names/counts look plausible

This repairs project metadata such as `local-projects`, `thread-project-assignments`, `project-writable-roots`, and `sidebar-project-thread-orders`.

## Safety Rules

- Do not remove `~\.codex\sessions`.
- Do not use `-Force` with recovery tools while Codex is open.
- Do not edit `state_5.sqlite` by hand unless a deterministic migration is required and backed up.
- Keep backups under `~\.codex\backups\...`.
- Treat the exact Codex state file layout as version-sensitive. Re-run diagnostics before applying old advice to a newer Codex Desktop build.
- After any repair, verify by reopening Codex and waiting for background refresh to settle.
