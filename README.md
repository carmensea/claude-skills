# claude-skills

A Git-backed home for your [Claude Code](https://claude.com/claude-code) skills, plus the small amount of infrastructure that makes them pleasant to use across several machines:

- **Verified sync.** Every machine fetches the repo and links its skills into `~/.claude/skills/`. An update is accepted only if every new commit is SSH-signed by a key *that machine* trusts. Anything else is refused and the last good version stays in place. Each machine picks its own policy: apply verified updates automatically (servers), or verify automatically but apply only after you review and approve (laptops; the default).
- **Persistent conversations.** On a server you SSH into, every Claude conversation runs in its own named window of one tmux session with Remote Control on. They survive dropped connections, show up in the Claude apps, and can be restored after a reboot.
- **Parallel work.** Several conversations per project, and git worktrees when they edit the same repository.

Plain bash and Python 3, no dependencies beyond git, tmux and the Claude CLI. Runs on macOS and Linux and never needs sudo.

## Contents

| Path | What |
|---|---|
| `skills/own/` | Skills written for this repo. |
| `skills/adapted/` | Skills derived from others' work. Each has an `UPSTREAM.md` with source, commit, license and changes. |
| `bin/` | `skill-sync`, `claude-sessions`, `reboosta`, `bootstrap`; linked into `~/.local/bin`. |
| `config/settings.managed.json` | The only Claude settings sync manages: one SessionStart hook. |
| `shell/` | Shared tmux settings and an opt-in, guarded SSH auto-attach. |
| `systemd/` | The Linux sync timer. |
| `external/` | Pinned third-party sources (`manifest.json`) and their licenses. |
| `docs/` | Guides for everything below. |
| `tests/` | Offline test suites, each sealed in a sandbox (`tests/lib/isolate.sh`) that can't reach real tmux, Claude, systemd or the network. Run `tests/run.sh`. |

## Skills

| Skill | Use |
|---|---|
| `/spawn <project>` | Start another conversation in its own tmux window, Remote Control on. `-w <name>` for a git worktree. Not the built-in `/new`, which clears the current conversation. |
| `sessions` | List, attach, resume, fork, close and restore conversations (`claude-sessions`). |
| `reboosta` | Boot and crash recovery for registered per-project Remote Control sessions. |
| `/move-chat` | Move the current conversation into the shared tmux session. |
| `ada-compliance` | Accessibility by default (WCAG 2.2 AA) for anything people see or operate: how to build to it and how to prove it. |
| `skill-sync` | Sync status, troubleshooting, publishing a new skill. |
| `/status-report` | A running status page with numbered questions for the user. |
| `/build-order` | Turn a plan into dependency-aware tickets, waves and a critical path. |
| `/research-spike` | Scope, research and plan large work before building it. |

## Quick start

1. **Get your own copy.** Fork this repo, or start a fresh history from it (see "Using this repo yourself" below). Sync only trusts commits signed by your own keys.
2. **Clone it** to `~/projects/claude-skills`. Other paths work too, because everything is found relative to the checkout.
3. **Create a signing key and trust list** for each machine ([docs/SIGNING.md](docs/SIGNING.md)).
4. **Verify the clone with git alone** before running any script from it ([docs/VERIFY.md](docs/VERIFY.md)).
5. **Preview, then bootstrap** ([docs/BOOTSTRAP.md](docs/BOOTSTRAP.md)):
   ```
   ~/projects/claude-skills/bin/bootstrap --dry-run       # shows everything it would do; changes nothing
   ~/projects/claude-skills/bin/bootstrap                 # laptop: updates wait for your approval
   ~/projects/claude-skills/bin/bootstrap --auto-attach --update-policy auto   # unattended server
   ```
6. **Start conversations** with `/spawn <project>` and manage them with `claude-sessions` ([docs/SESSIONS.md](docs/SESSIONS.md)).

## Command reference

**Skills** (type them in a Claude conversation, or just ask in plain words)

| Command | Does |
|---|---|
| `/spawn <project or path>` | new conversation in its own tmux window, Remote Control on, on Sonnet unless the project sets a model. `-m model`, `-n name`, `-w [name]` (new git worktree), `--create` (new folder under your home), `--trust` (answer the folder-trust prompt) |
| `/move-chat` | move this conversation into the shared tmux session (restarts it with the same history if it isn't in tmux) |
| "which conversations are running?" | the `sessions` skill: list, attach, resume, close, restore |
| `/status-report [project]` | a status page since the last report, with numbered questions |
| `/build-order <plan or feature>` | tickets, dependency waves and a critical path |
| `/research-spike <idea>` | scope, research and plan large work before building |
| `/ada-compliance [audit\|fix <url or path>]` | check or fix accessibility; also applies on its own to interface work |
| "sync my skills" | the `skill-sync` skill: status, troubleshooting, publishing a skill |

**Sessions** (`claude-sessions`, in a terminal)

```
claude-sessions list [--all]           # conversations, folders, tmux windows, session IDs
claude-sessions spawn <project> [...]  # what /spawn runs; --dry-run shows the command
claude-sessions attach [name]          # open the shared "claude" tmux session
claude-sessions resume <name> [--fork] # reopen a stopped conversation in a new window
claude-sessions close <name> --yes     # /exit it and close its window (transcript kept)
claude-sessions adopt <tmux target>    # pull a running window into the shared session, no restart
claude-sessions restore [--dry-run]    # after a reboot: reopen every registered conversation
claude-sessions forget <name>          # drop it from the registry
```

**tmux** (prefix is the default `Ctrl-b`)

| Keys | Does |
|---|---|
| `Ctrl-b d` | detach: everything keeps running |
| `Ctrl-b w` | pick a window from a list |
| `Ctrl-b n` / `p` / `0`–`9` | next / previous / numbered window |
| `Ctrl-b ,` | rename the window |
| `Ctrl-b [` then `q` | scroll back, then leave (or scroll with the mouse) |
| `Ctrl-b m` | mouse on or off (hold Shift to select text when on) |
| `tmux ls` | sessions; `touch ~/.no-auto-tmux` stops auto-attach on SSH |

**Sync** (`skill-sync`)

```
skill-sync status                  # policy, version, pending update, pin, last run
skill-sync review [--diff]         # the verified update waiting for you
skill-sync apply <commit>          # apply it (asks to confirm)
skill-sync                         # fetch, verify, link (applies only under update_policy=auto)
skill-sync verify                  # every commit signed by a key you trust?
skill-sync doctor                  # dependency and setup checks
```

**Recovery**

```
skill-sync rollback                # list earlier trusted versions
skill-sync rollback <commit>       # go back on this machine and pin there; skill-sync apply <commit> undoes it
# after revoking a signing key: put the last commit you reviewed in ~/.config/claude-skills/trusted_commits (docs/SIGNING.md)
claude-sessions restore            # conversations after a reboot
bin/bootstrap --uninstall          # remove everything bootstrap added (backups are kept)
skill-sync uninstall               # remove only the hook, links and timer
```

Settings backups are in `~/.local/state/claude-skills/backups/`. Everything else is in [docs/ROLLBACK.md](docs/ROLLBACK.md).

## Using this repo yourself

Commit signatures tie every machine to the keys its owner trusts, so a copy of this repo needs a history signed by you:

```
git clone https://github.com/carmensea/claude-skills ~/projects/claude-skills
cd ~/projects/claude-skills && rm -rf .git && git init -b main
# create your key and ~/.config/claude-skills/allowed_signers first (docs/SIGNING.md)
git add -A
git -c gpg.format=ssh -c user.signingkey=$HOME/.ssh/claude-skills-signing.pub commit -S -m "Initial import"
git remote add origin git@github.com:<you>/claude-skills.git && git push -u origin main
```

Then personalize it: edit or remove skills, and set machine-specific options in `~/.config/claude-skills/config`, which isn't in the repo. To take later improvements from upstream, review the diff and re-commit it yourself, signed.

## How it fits together

```
 GitHub (main) ──fetch──▶ skill-sync ──verify every new commit against
                             │          ~/.config/claude-skills/allowed_signers
                             │          (not in the repo) ── fail ──▶ stay on last good
                             ▼ ok
   fast-forward (auto) ▶ link skills/*  ▶ ~/.claude/skills/<name>
                        link bin/*     ▶ ~/.local/bin/
                        merge hook     ▶ ~/.claude/settings.json (backup first)
 policy auto: applied at once.  policy approve: waits for `skill-sync review` + `skill-sync apply <commit>`
 triggers: SessionStart hook (every machine), systemd timer every 15 min (Linux), by hand
```

## Documentation

| Guide | Covers |
|---|---|
| [BOOTSTRAP](docs/BOOTSTRAP.md) | Setting up a new machine; machine-local config files |
| [VERIFY](docs/VERIFY.md) | Checking a clone with git alone before running anything from it |
| [SIGNING](docs/SIGNING.md) | Signing keys, trust lists, rotating and revoking keys |
| [SKILL-SYNC](docs/SKILL-SYNC.md) | Update policies, review and approval, what sync never does, troubleshooting |
| [SESSIONS](docs/SESSIONS.md) | tmux, attaching and detaching, resuming, recovering after a reboot, phones and tablets |
| [REBOOSTA](docs/REBOOSTA.md) | Remote Control recovery after reboots and crashes: setup and diagnostics |
| [WORKTREES](docs/WORKTREES.md) | Several agents working on one repository |
| [EXTERNAL](docs/EXTERNAL.md) | Third-party skills, plugins and pins |
| [DASHBOARD-FEED](docs/DASHBOARD-FEED.md) | A sanitized JSON feed of conversations for a dashboard |
| [SECURITY](docs/SECURITY.md) | Threat model and controls |
| [ROLLBACK](docs/ROLLBACK.md) | Undoing any part of it |

## Adding a skill

1. Create `skills/own/<name>/SKILL.md` with `name` and `description` front matter. If it is derived from someone else's work, put it in `skills/adapted/<name>/` with an `UPSTREAM.md`, copy the license into `external/licenses/`, and add an entry to `external/manifest.json`.
2. Run `tests/run.sh`, commit (signed automatically) and push to `main`.
3. Machines with `update_policy=auto` link it at their next session start, or within 15 minutes on Linux. Machines with `approve` show it as waiting until you run `skill-sync apply`. It loads in the next conversation.

## Requirements

git 2.34+ (SSH signatures), Python 3.8+, OpenSSH `ssh-keygen`, tmux 3.0+ for the session tools, and the Claude Code CLI. On Linux, systemd user services are needed for the timer, which is optional. Scripts and tests support macOS's bash 3.2 and BSD tools; CI runs the tests on Ubuntu and macOS.

## Credits and license

MIT, see [LICENSE](LICENSE). Several skills are adapted from [its-everdred/skills](https://github.com/its-everdred/skills) (MIT). Each adapted skill's `UPSTREAM.md` records what it came from and what changed, and the upstream license texts are in `external/licenses/`.
