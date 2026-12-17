# Reboosta

Reboosta restores registered Claude Remote Control conversations as per-project sessions on the default tmux socket. The systemd user boot unit waits 30 seconds before the first restore. The watchdog starts after 90 seconds and checks again 60 seconds after each run. It starts missing sessions and warns about existing sessions whose panes no longer run Claude.

The registry is `~/.config/claude-sessions/sessions.tsv` with one `name|directory|session_id` per line. Lines beginning with `#` are comments. Reboosta shares the existing registry and pause markers with an existing hand-made restore setup. The units call a stable script at `~/bin/restore-claude-sessions`.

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
| Register a named live conversation | `reboosta add myapp --from-running` |
| Register a known session ID | From its project folder, run `reboosta add myapp SESSION_ID` |
| Preview and restore missing sessions | `reboosta restore --dry-run` then `reboosta restore` |
| Skip automatic and manual recovery for a project | `reboosta pause myapp` |
| Make a project eligible again | `reboosta resume myapp` |
| Unregister a project | `reboosta remove myapp` |
| Diagnose setup and see recent logs | `reboosta doctor` and `reboosta logs 50` |
| Prepare to reboot | `reboosta reboot` prints status, a checklist and the admin command |

Discovery matches a live metadata entry's name or the tmux session that contains its process. If several conversations match, use the intended session ID from its project folder. Use a unique registration name. tmux treats periods in session names as underscores, so `my.app` and `my_app` would collide. Pause, resume and remove change recovery registration while leaving running conversations alone.

If a session shows `no-claude`, attach and inspect its panes. Reboosta will leave them alone. With nested tmux, **Ctrl-b Ctrl-b d** detaches the inner session when both use the default prefix. Use `reboosta logs` to see boot and watchdog messages.
