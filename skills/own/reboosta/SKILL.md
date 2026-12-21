---
name: reboosta
description: Use when asked to recover or monitor Claude Remote Control conversations after a server reboot or crash, register a conversation for recovery, or prepare a server reboot. Wraps reboosta for per-project tmux and native background sessions.
argument-hint: [status | add <name> | remove <name> | pause <name> | resume <name> | restore | migrate <name> | history <name> | logs | doctor | install | reboot]
---

# Reboosta

Reboosta recovers registered tmux and native background conversations with Claude Remote Control. It uses tmux’s default socket for tmux registrations. `/spawn` starts conversations as windows of the shared `claude` tmux session, which `claude-sessions` manages. Those conversations are eligible for Reboosta recovery only after you add them. Full guide in `docs/REBOOSTA.md` in the claude-skills repo.

| Ask | Run |
|---|---|
| What's protected or running | `reboosta status` |
| Protect this conversation | `reboosta add NAME --from-running` or `reboosta add NAME SESSION_ID` from its project directory. Add `--mode tmux\|bg` to choose the mode explicitly |
| Unregister | `reboosta remove NAME` |
| Skip or re-enable recovery | `reboosta pause NAME` or `reboosta resume NAME` |
| Preview or restore missing sessions | `reboosta restore --dry-run` or `reboosta restore` |
| Change recovery mode | `reboosta migrate NAME --to bg\|tmux [--id ID] [--dry-run]` |
| Read registration and ID history | `reboosta history NAME` |
| See recent recovery logs | `reboosta logs [N]` |
| Diagnose the setup | `reboosta doctor` |
| Set up recovery on this server | `reboosta install --dry-run`, then `reboosta install` when requested |
| Prepare a reboot | `reboosta reboot` for the checklist and admin command |

Rules

- Never kill or stop a running session. An existing tmux session without a conversation gets a warning.
- Never migrate unless asked.
- Remote Control status `unknown` is expected and does not indicate a failure.
- Never reboot the host or run sudo. Print the checklist and command for the owner or admin.
- Run `add` only when the user asked to register that specific conversation. Never register Gas City workers.
