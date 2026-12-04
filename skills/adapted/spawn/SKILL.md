---
name: spawn
description: Use when the user types /spawn or asks to open, start or spawn another Claude conversation in a project or folder ("/spawn myapp", "/spawn ~/experiments/new-thing", "open a second chat in myapp on its own worktree"). Starts it in its own named window of the shared "claude" tmux session with Remote Control on, so it appears in the Claude app and survives SSH disconnects. This is not the built-in /new, which clears the current conversation.
argument-hint: <project or path> [-m model] [-n name] [-w worktree] [--create] [--trust]
---

# Spawn a conversation

Open a new Claude Code conversation in a project on this machine, without touching the current one.

## Steps

1. Run the launcher with the user's words as arguments (it is on PATH; the fallback path is `~/.claude/skills/sessions/scripts/claude-sessions`):
   ```
   claude-sessions spawn <project or path> [options]
   ```
   - A bare name (`myapp`, `website`) is looked up in the aliases file, the project roots and the folders of past conversations. A path (`~/x`, `./x`, `/srv/x`) is used as given.
   - `--create` only when the user asked for a new folder. It refuses anything outside the home folder.
   - `-w <name>` when the user wants a separate git worktree, or when `claude-sessions list` shows another conversation already working in the same repository and the user wants parallel work. See `docs/WORKTREES.md`.
   - `-n <name>` when the user gives the conversation a name.
   - `-m <model>` only when the user names a model (`/spawn myapp opus`, "use haiku"). Otherwise leave it out: new conversations get `spawn_model` from the config (Sonnet by default), and a model set in the project's own `.claude/settings` is respected. Never pick a model yourself.
   - `--trust` only when the user says to trust the folder. Otherwise Claude asks once in the new window.
   - Never add permission flags (`--dangerously-skip-permissions`, `--permission-mode ...`) unless the user asks for them in this request. Pass them after `--`.
2. If it reports that the name matches several folders, show them and ask which one. Don't guess.
3. Report what it printed: the conversation name, folder, tmux window, session ID, Remote Control link, the attach command and any notes. If it says Claude is waiting at a prompt (folder trust), tell the user to attach and answer it.

Everything after the launch happens in the new window. This conversation keeps going as before.
