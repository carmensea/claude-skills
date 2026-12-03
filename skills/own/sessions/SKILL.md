---
name: sessions
description: Use when the user asks which Claude conversations are running on this machine, where one is, or wants to attach to, resume, reopen, close, adopt or restore conversations (for example after a reboot). Wraps the claude-sessions command, which joins Claude's own session list with the shared "claude" tmux session.
argument-hint: [list | resume <name> | close <name> | restore]
---

# Sessions

`claude-sessions` manages conversations as windows of the shared tmux session `claude`. Full guide: `docs/SESSIONS.md` in the claude-skills repo.

| Ask | Run |
|---|---|
| What's running / where is X | `claude-sessions list` (add `--all` for stopped and closed ones) |
| Reopen a stopped conversation | `claude-sessions resume <name or session id>` |
| A copy of a running one | `claude-sessions resume <name> --fork` |
| End one | `claude-sessions close <name> --yes` |
| After a reboot | `claude-sessions restore --dry-run`, then `claude-sessions restore` |
| Pull a chat from another tmux session | `claude-sessions adopt <session:window>` (no restart) |

Rules:
- `close` only when the user asked to end that specific conversation. Never close, adopt or move other conversations on your own.
- `attach` needs a terminal; from inside Claude, tell the user to run `claude-sessions attach <name>` themselves.
- Report the list as a short table: window, status, name, folder.
