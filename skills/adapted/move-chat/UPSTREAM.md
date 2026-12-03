# Provenance: move-chat

Adapted from `move-chat` in https://github.com/its-everdred/skills at 3b5edd83278f181ee9622d609228600dc481a21f (MIT, © 2026 everdred).

What changed:
- A chat already in another tmux session is moved with `tmux move-window`, without a restart.
- Only a chat outside tmux is stopped and resumed, and only after an explicit `--restart --yes`.
- The folder and name are recorded before stopping, so the resume cannot lose them.
- Permission flags are not carried over; the resumed chat starts with your normal settings.
- The logic lives in `claude-sessions move`.
