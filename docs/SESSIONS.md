# Conversations and tmux

On a machine you reach over SSH, every Claude conversation lives in its own named window of one tmux session, `claude`. tmux keeps running when SSH drops, so conversations keep running too. Remote Control is on for each one, so the Claude apps (phone, tablet, desktop, claude.ai/code) can use it with no terminal at all.

## Everyday commands

| Want | Do |
|---|---|
| Start a conversation | `/spawn myapp` in any Claude chat, or `claude-sessions spawn myapp` in a shell |
| Second one in the same project | `/spawn myapp` again: it gets window `myapp-2` |
| Parallel work on one repository | `/spawn myapp -w fix-login` (a git worktree; see WORKTREES.md) |
| New project folder | `/spawn ~/experiments/my-new-project --create` |
| What's running | `claude-sessions list` (`--all` adds stopped and closed ones) |
| Go to the session | `claude-sessions attach`, or `claude-sessions attach myapp` for one window |
| Leave it running | detach: **Ctrl-b d** |
| End one | `claude-sessions close myapp-2` (asks first; the transcript is kept) |
| Reopen one | `claude-sessions resume myapp-2` (same conversation, same session ID) |
| A copy of a running one | `claude-sessions resume myapp --fork` |
| Bring a chat into tmux | `/move-chat` inside it |

`TARGET` in these commands can be the window name, the conversation name, or a session ID (or its first characters).

## Getting there over SSH

```
ssh myserver           # with bootstrap --auto-attach, lands in the "claude" tmux session
# or, when Claude runs under another account:
ssh myserver
sudo -iu <claude-user> # attaches the same way
```

The attach happens only for an interactive terminal that came in over SSH or sudo and is not already inside tmux. These never attach: `ssh myserver <command>`, scp, sftp, rsync, `sudo -iu <user> <command>`, cron and systemd jobs, Claude's own tool shells, and terminals whose `$TERM` says they are already in tmux or screen. That last case covers running tmux on your laptop too, so nested tmux is avoided. Use `claude-sessions attach` there.

Bypass:
- once: `ssh -t myserver 'NO_AUTO_TMUX=1 bash -l'`, or `sudo -iu <user> env NO_AUTO_TMUX=1 bash -l`
- until you undo it: `touch ~/.no-auto-tmux` (remove the file to re-enable)
- or just detach (Ctrl-b d): you land in a normal shell.

## tmux keys (prefix is Ctrl-b)

| Keys | Does |
|---|---|
| Ctrl-b d | detach (everything keeps running) |
| Ctrl-b w | pick a window from a list with previews |
| Ctrl-b n / p | next / previous window |
| Ctrl-b 0…9 | window by number |
| Ctrl-b ' | window by number above 9 |
| Ctrl-b [ | scroll mode (q to leave); the mouse wheel also scrolls |
| Ctrl-b m | mouse on/off (with mouse on, hold Shift to select text) |
| Ctrl-b , | rename the window (spawned windows keep their names otherwise) |

Don't type `exit` or Ctrl-d in a Claude window to leave: that ends the shell. Detach instead. If Claude itself exits, the window keeps a shell and prints the resume command.

## From a phone or tablet

- **No terminal needed:** open the Claude app → Code. Each conversation shows under its name, for example `myserver · myapp`. Remote Control works as long as the conversation runs in tmux; your laptop can be off.
- **With a terminal app** (Blink, Termius): `ssh myserver` and you're in the session. Ctrl-b w lists the windows.

## Session IDs and the registry

`claude-sessions` keeps `~/.local/state/claude-sessions/registry.json`: for each conversation it started, adopted or moved, the session ID, folder, window and name. It is what `resume` and `restore` read. Conversations it never saw are still listed (from `claude agents --json`) but can't be restored automatically.

## After a reboot

tmux and every Claude process are gone after a reboot. Transcripts and the registry are on disk.

```
ssh myserver                      # creates an empty "claude" session; detach with Ctrl-b d
claude-sessions restore --dry-run # what would come back
claude-sessions restore           # reopens each one in its own window, Remote Control on
claude-sessions list
```

- A conversation is restored with `claude --resume <id>`, so it continues where it stopped. Work that was mid-tool-call when the machine went down is not re-run.
- Conversations you closed on purpose are not restored. Reopen one with `claude-sessions resume <name>`.
- Something not in the registry: `claude-sessions resume <session id>` (from `claude --resume`'s picker or `~/.claude/projects/*/`).

## Closing on purpose

`claude-sessions close <target>` sends `/exit` to that conversation (it refuses a busy one unless `--force`), waits for it to end, marks it closed so `restore` skips it, and closes the window (`--keep-window` keeps it). Worktree conversations always keep their worktree. Nothing is deleted; `resume` brings it back.

## Moving existing conversations into tmux

- In another tmux session: `claude-sessions adopt <session>:<window>`. It moves the window with `tmux move-window` and does not restart Claude.
- In a plain terminal: run `/move-chat` inside it. It stops that process and resumes the same conversation in a new window, which takes a few seconds. Remote Control comes back under the same name.
- Without stopping it: `claude-sessions resume <id> --fork` makes a copy with a new session ID in tmux. Close the original when convenient.

## Troubleshooting

| Symptom | Fix |
|---|---|
| A new conversation stops at a prompt to pick a model or set up usage credits | `/spawn` starts new conversations on `spawn_model` (default `sonnet`), unless you pass `-m <model>`, the project's `.claude/settings.json` names a model, or `ANTHROPIC_MODEL` is set. Set `spawn_model` in `~/.config/claude-skills/config` to a model your plan includes. Resumed and restored conversations always keep their own model. |
| A conversation runs inside another tmux server (`tmux -L`/`-S`) | That counts as outside the shared session: `/move-chat` restarts it there with its history. |
| A window shows a folder-trust prompt | The folder is new to Claude. Answer it in the window, or spawn with `--trust`. |
