---
name: reboosta
description: Use when asked to recover or monitor Claude Remote Control conversations after a server reboot or crash, register a conversation for recovery, or prepare a server reboot. Wraps reboosta for per-project tmux sessions on the default socket.
argument-hint: [status | add <name> | remove <name> | pause <name> | resume <name> | restore | logs | doctor | install | reboot]
---

# Reboosta

Reboosta brings registered per-project tmux sessions back after a reboot or crash, with Claude Remote Control. It uses tmux's default socket. `/spawn` starts conversations as windows of the shared `claude` tmux session, which `claude-sessions` manages. Those conversations are eligible for Reboosta recovery only after you add them. Full guide in `docs/REBOOSTA.md` in the claude-skills repo.

| Ask | Run |
|---|---|
| What's protected or running | `reboosta status` |
| Protect this conversation | `reboosta add NAME --from-running` or `reboosta add NAME SESSION_ID` from its project directory |
| Unregister | `reboosta remove NAME` |
| Skip or re-enable recovery | `reboosta pause NAME` or `reboosta resume NAME` |
| Preview or restore missing sessions | `reboosta restore --dry-run` or `reboosta restore` |
| See recent recovery logs | `reboosta logs [N]` |
| Diagnose the setup | `reboosta doctor` |
| Set up recovery on this server | `reboosta install --dry-run`, then `reboosta install` when requested |
| Prepare a reboot | `reboosta reboot` for the checklist and admin command |

Rules

- Never kill or stop a running session. An existing tmux session without Claude gets a warning.
- Never reboot the host or run sudo. Print the checklist and command for the owner or admin.
- Run `add` only when the user asked to register that specific conversation. Never register Gas City workers.
