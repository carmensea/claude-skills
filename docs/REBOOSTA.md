# Reboosta

Reboosta recovers registered Claude Remote Control conversations in two modes. `tmux` runs a conversation in a per-project session on the default socket. `bg` uses Claude Code’s native background sessions, which survive SSH logout. The systemd user boot unit waits 30 seconds before the first restore. The watchdog starts after 90 seconds and checks again 60 seconds after each run.

The registry is `~/.config/claude-sessions/sessions.tsv`. Each row is `name|directory|session_id|mode`. Legacy three-field rows use `tmux`. The name identifies the registration even when a background resume creates a new session ID. Lines beginning with `#` are comments. The units call `~/bin/restore-claude-sessions`, which uses the installed `~/bin/reboosta-agents.py` helper.

`/spawn` opens windows in the shared `claude` tmux session. Register those conversations explicitly if you want Reboosta to recover them in their own sessions. Use one recovery workflow per conversation to avoid opening the same transcript from both registries. See [Conversations and tmux](SESSIONS.md).

## Install on a new server

Use Linux with systemd user services, tmux, Bash, Python 3, `flock` and an executable Claude CLI at `~/.local/bin/claude`. Run the following as the account that owns the sessions.

```bash
reboosta install --dry-run
reboosta install
reboosta doctor
```

The installer keeps the registry and backs up changed scripts and units before replacing them. Ask an admin to enable linger so the user manager runs at boot and stays up when you log out.

```bash
sudo loginctl enable-linger <user>
```

For shells that lack the user-bus environment, such as shells entered with `sudo -iu`, add these lines to `~/.bashrc`. Reboosta also supplies these defaults itself.

```bash
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS-unix:path=$XDG_RUNTIME_DIR/bus}"
```

## Daily use

| Want | Run |
|---|---|
| Check recovery and unit state | `reboosta status` |
| Register a named live conversation | `reboosta add myapp --from-running [--mode tmux\|bg]` |
| Register a known session ID | From its project folder, run `reboosta add myapp SESSION_ID` |
| Preview and restore missing sessions | `reboosta restore --dry-run` then `reboosta restore` |
| Skip automatic and manual recovery for a project | `reboosta pause myapp` |
| Make a project eligible again | `reboosta resume myapp` |
| Unregister a project | `reboosta remove myapp` |
| Read ID history | `reboosta history myapp` |
| Diagnose setup and see recent logs | `reboosta doctor` and `reboosta logs 50` |
| Prepare to reboot | `reboosta reboot` prints status, a checklist and the admin command |

Discovery uses `claude agents --json` to match the exact name or the tmux session containing the process. If several conversations match, specify the intended ID from its project directory. Discovery infers background mode from an agent’s kind. Explicit registration defaults to tmux and accepts `--mode bg`. tmux treats periods as underscores, so names that differ only in those characters collide.

## Health and recovery

- **PROCESS** shows whether a matching background agent or tmux pane exists. `unknown` means the relevant discovery source was unreadable. `paused` means recovery is disabled for the registration.
- **CONVERSATION** compares the running session ID with the registered ID. `drifted` shows the first eight characters of a different ID. A tmux conversation must be in the registered pane’s process tree. A dashboard with no conversation appears as `no-conversation` and gets a warning.
- **REMOTE** is always `unknown`. The optional timestamp comes from the current transcript’s last reported active status, which is historical. Unknown Remote Control health is expected.

Recovery leaves existing sessions and panes alone, including busy, waiting, idle and done background agents. It skips Gas City rows and warns about them. Background recovery launches only when discovery confirms the conversation is absent. A pending launch suppresses another launch for five minutes while the watchdog checks for the agent. A replacement ID is saved only after the new transcript proves lineage and contains all non-synthetic user and assistant UUIDs from the old transcript. Attempts are limited to three in a rolling hour. A `gave-up` registration needs `reboosta resume myapp` or `reboosta restore myapp --force` to clear that state.

If the discovery recheck finds a stopped background session with the registered session ID and a valid short agent ID, recovery uses `claude respawn` to preserve the session ID and Remote Control.

## Migrate a registration to background mode

Once the intended background conversation is running, preview the change, check the lineage report and apply it. Add `--id ID` when selecting a specific background session.

```bash
reboosta migrate myapp --to bg --dry-run
reboosta migrate myapp --to bg
reboosta status
```

Check the mode and ID in status. Reboosta leaves the old tmux session alone. The owner decides when to close it.

## Roll back

Use `reboosta history myapp` to identify the old ID, then preview and apply the registration rollback. Include `--id ID` if restoring the prior conversation ID. The owner decides when to close any remaining background session.

```bash
reboosta migrate myapp --to tmux --id SESSION_ID --dry-run
reboosta migrate myapp --to tmux --id SESSION_ID
reboosta status
```

`sessions.tsv.bak` contains the registry before its most recent write. Inspect it alongside `history/myapp.log` before using it to recover a prior row. Both live under `~/.config/claude-sessions/`. To roll back the software, check out the previous version from Git and run that version’s `reboosta install`. The installer keeps changed scripts and units in `*.bak-<stamp>` files. Version 1 ignores four-field rows with a warning, so ensure registrations intended for version 1 are in the legacy three-field form before switching versions.
