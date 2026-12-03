# Bootstrapping a machine

Works on macOS and Linux. Needs git 2.34+, Python 3 and ssh-keygen; tmux for the session tools (`brew install tmux` / `apt install tmux`). Never needs sudo.

## 1. Clone your copy

```
git clone git@github.com:<you>/claude-skills.git ~/projects/claude-skills
```

## 2. Keys and trust

Follow [SIGNING.md](SIGNING.md): create this machine's signing key and `~/.config/claude-skills/allowed_signers`. Then check the clone before running anything from it:

```
~/projects/claude-skills/bin/skill-sync verify
```

## 3. Bootstrap

```
~/projects/claude-skills/bin/bootstrap                 # laptop / desktop
~/projects/claude-skills/bin/bootstrap --auto-attach   # a server you SSH into
```

It:
1. Checks dependencies. It refuses to continue if any commit is unsigned or signed by an unknown key.
2. Configures signed commits in the checkout, if `~/.ssh/claude-skills-signing` exists.
3. Writes `~/.config/claude-skills/config` and an empty `projects` alias file, if they're missing.
4. Links the skills into `~/.claude/skills/` and the commands into `~/.local/bin/`.
5. Merges the SessionStart hook into `~/.claude/settings.json`. It backs the file up first and keeps existing hooks.
6. On Linux, installs and starts the `skill-sync.timer` user timer (`--no-timer` to skip).
7. Creates `~/.tmux.conf` sourcing `shell/tmux.conf` if you have none. If you already have one, it prints the line to add.
8. With `--auto-attach`, adds a marked, guarded block to `~/.bashrc` that attaches SSH logins to tmux ([SESSIONS.md](SESSIONS.md)).
9. Runs `skill-sync doctor`.

Re-running only fills in what is missing. Preview with `--dry-run`; undo with `--uninstall`.

Make sure `~/.local/bin` is on your `PATH`; `doctor` tells you if it isn't.

## 4. Linux: keep the timer running while logged out

User timers stop when your last session ends, unless lingering is enabled. Someone with admin rights runs this once; the account itself never needs sudo:

```
sudo loginctl enable-linger <user>
```

Without it, the SessionStart hook still syncs whenever a conversation starts.

## Machine-local settings (`~/.config/claude-skills/`, never synced)

| File | Holds |
|---|---|
| `allowed_signers` | public keys whose commits this machine accepts |
| `config` | `KEY=VALUE` lines: `machine_label` (prefix for conversation names, default the hostname), `tmux_session` (default `claude`), `spawn_roots` (colon-separated folders `/spawn` searches, default `~/projects:~/code:~/src:~/experiments`) |
| `projects` | aliases for `/spawn`: one `name /path` per line, checked first |
| anything else | your own notes about this machine; nothing here is read by sync |

## A server reached through another account

If you log in as one user and switch to the account Claude runs under (`sudo -iu <claude-user>`), install everything as that account. The auto-attach recognises the sudo login, and `sudo -iu <claude-user> <command>` still runs commands without attaching. If the project folders can't be listed, add them to `spawn_roots` or `projects`. A direct lookup by name still works.
