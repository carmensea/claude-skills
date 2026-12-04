# Bootstrapping a machine

Works on macOS and Linux. Needs git 2.34+, Python 3 and ssh-keygen; tmux for the session tools (`brew install tmux` / `apt install tmux`). Never needs sudo.

## 1. Clone your copy

```
git clone git@github.com:<you>/claude-skills.git ~/projects/claude-skills
```

## 2. Keys and trust

Follow [SIGNING.md](SIGNING.md): create this machine's signing key and `~/.config/claude-skills/allowed_signers`. Then check the clone **with git alone**, before running any script from it: run the command in [VERIFY.md](VERIFY.md). Every commit must show `G`, and the files must match.

## 3. Preview, then bootstrap

```
~/projects/claude-skills/bin/bootstrap --dry-run       # prints every file, link, setting and unit it would touch; changes nothing
~/projects/claude-skills/bin/bootstrap                 # laptop / desktop (update policy: approve)
~/projects/claude-skills/bin/bootstrap --auto-attach --update-policy auto   # an unattended server you SSH into
```

| Option | Effect |
|---|---|
| `--update-policy approve\|auto\|manual` | how verified updates are applied on this machine ([SKILL-SYNC.md](SKILL-SYNC.md)); default `approve` |
| `--no-hook` | never touch `~/.claude/settings.json` (saved as `manage_hook=no`); updates are then found by the timer or `skill-sync sync` |
| `--no-timer` | no systemd timer (Linux) |
| `--no-tmux-conf` | don't create `~/.tmux.conf` |
| `--auto-attach` | attach SSH logins to tmux (servers only) |
| `--dry-run` | preview everything above; nothing is written, not even a lock or state folder |
| `--uninstall` | remove what bootstrap added |

It:
1. Checks dependencies. It refuses to continue if any commit is unsigned or signed by an unknown key.
2. Saves the update policy, and `manage_hook=no` if you passed `--no-hook`, to `~/.config/claude-skills/config`.
3. Configures signed commits in the checkout (`.git/config` only), if `~/.ssh/claude-skills-signing` exists.
4. Writes `~/.config/claude-skills/config` and an empty `projects` alias file, if they're missing. An existing config keeps every line; only missing keys are added.
5. Links the skills into `~/.claude/skills/` and the commands into `~/.local/bin/`.
6. Adds one SessionStart hook to `~/.claude/settings.json`, unless `--no-hook`. It backs the file up first and keeps every other setting and hook. A symlinked file stays a symlink. An invalid file is reported and left alone.
7. On Linux, installs and starts the `skill-sync.timer` user timer (`--no-timer` to skip).
8. Creates `~/.tmux.conf` sourcing `shell/tmux.conf` if you have none. If you already have one, it is left alone and the line to add is printed.
9. With `--auto-attach`, appends a marked, guarded block to `~/.bashrc` that attaches SSH logins to tmux ([SESSIONS.md](SESSIONS.md)).
10. Runs `skill-sync doctor`.

It never touches `~/.claude.json` (MCP servers, projects), `.mcp.json` files, any `CLAUDE.md`, `~/.claude/settings.local.json`, agents, commands or keybindings. Nor does it replace a skill or command of yours with the same name as one of ours; it reports the clash and leaves yours in place. `tests/bootstrap-test.sh` checks all of this file by file against a pre-populated home folder.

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
| `config` | `KEY=VALUE` lines: `update_policy` (`approve`, `auto` or `manual`), `manage_hook` (`yes`/`no`), `machine_label` (prefix for conversation names, default the hostname), `tmux_session` (default `claude`), `spawn_roots` (colon-separated folders `/spawn` searches, default `~/projects:~/code:~/src:~/experiments`), `spawn_model` (model for new `/spawn` conversations, default `sonnet`; empty leaves it to Claude) |
| `projects` | aliases for `/spawn`: one `name /path` per line, checked first |
| anything else | your own notes about this machine; nothing here is read by sync |

## A server reached through another account

If you log in as one user and switch to the account Claude runs under (`sudo -iu <claude-user>`), install everything as that account. The auto-attach recognises the sudo login, and `sudo -iu <claude-user> <command>` still runs commands without attaching. If the project folders can't be listed, add them to `spawn_roots` or `projects`. A direct lookup by name still works.
