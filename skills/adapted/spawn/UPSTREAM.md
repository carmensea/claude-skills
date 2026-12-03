# Provenance: spawn

Adapted from `new` in https://github.com/its-everdred/skills at 3b5edd83278f181ee9622d609228600dc481a21f (MIT, © 2026 everdred; license in `external/licenses/its-everdred-skills.LICENSE`).

What changed:
- Renamed to `spawn`: `/new` is a built-in alias of `/clear` in Claude Code 2.1.x.
- The launcher is `claude-sessions spawn` (skills/own/sessions), shared with resume, restore and move.
- One shared tmux session (`claude`) with a window per conversation, instead of a tmux session per chat.
- Project discovery: aliases, configured roots, past conversation folders; ambiguity is reported, not guessed.
- Permission flags are never inherited from the calling session; the folder-trust prompt is answered only with `--trust`.
- `--session-id` is chosen up front and recorded in a registry, so conversations can be listed, resumed and restored.
- Worktrees use Claude's own `--worktree`.
- Dropped: second-account support (switch-login), desktop terminal windows, the fixed `claudes` window list.
