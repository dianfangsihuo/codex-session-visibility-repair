# Codex Session Visibility Repair

## 中文介绍

`codex-session-visibility-repair` 是一个面向 Windows 上 Codex Desktop 的修复型 Codex skill。它用于诊断和修复本地会话仍然存在，但项目侧边栏显示 `No chats`、`暂无对话`，或者启动时会话短暂出现后又消失的问题。

这个 skill 重点处理本地索引和显示状态异常，常见位置包括：

- `~\.codex\state_5.sqlite`：线程列表和索引状态。
- `~\.codex\.codex-global-state.json`：项目、侧边栏和线程映射状态。
- `~\.codex\sessions`：本地会话 transcript 文件，修复流程不会删除这里的数据。

包含的脚本：

- `scripts\diagnose_visibility.ps1`：只读诊断脚本，检查会话文件、状态数据库、项目映射和相关日志。
- `scripts\reset_state_db.ps1`：状态数据库重建辅助脚本，会先备份，再把 `state_5.sqlite` 相关文件移走，等待 Codex 重新生成。

安全边界：

- 不删除 `~\.codex\sessions`。
- 重置前要求完全关闭 Codex Desktop。
- 重要状态文件会先备份到 `~\.codex\backups\...`。
- 适用于 Codex Desktop Windows 本地状态问题，不是云端账号、同步或所有数据丢失场景的万能恢复工具。

## English

`codex-session-visibility-repair` is a Codex skill for diagnosing and repairing local Codex Desktop session visibility issues on Windows. It is intended for cases where the local session files still exist, but projects show `No chats`, `暂无对话`, or chats briefly appear after startup and then disappear.

The skill focuses on local index and display state, especially:

- `~\.codex\state_5.sqlite`: thread list and index state.
- `~\.codex\.codex-global-state.json`: project, sidebar, and thread mapping state.
- `~\.codex\sessions`: local session transcript files, which the repair flow does not delete.

Included scripts:

- `scripts\diagnose_visibility.ps1`: read-only diagnostics for session files, state DB health, project mappings, and relevant logs.
- `scripts\reset_state_db.ps1`: state DB rebuild helper that backs up important files and moves `state_5.sqlite` files aside so Codex can recreate them.

Safety boundaries:

- Never deletes `~\.codex\sessions`.
- Requires Codex Desktop to be fully closed before a state DB reset.
- Backs up important state files under `~\.codex\backups\...`.
- Targets Codex Desktop local Windows state issues. It is not a universal recovery tool for cloud account, sync, or fully deleted data problems.

## Install

Clone the skill into the standard Codex skills folder:

```powershell
git clone https://github.com/dianfangsihuo/codex-session-visibility-repair.git "$env:USERPROFILE\.codex\skills\codex-session-visibility-repair"
```

Then ask Codex to use `codex-session-visibility-repair` when project chats are missing or disappearing.

## Run Diagnostics Manually

```powershell
cd "$env:USERPROFILE\.codex\skills\codex-session-visibility-repair"
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\diagnose_visibility.ps1
```

Run the reset script only after reading the diagnostic result and fully closing Codex Desktop:

```powershell
.\scripts\reset_state_db.ps1
```
