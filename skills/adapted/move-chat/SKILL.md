---
name: move-chat
description: Move this Claude Code conversation into the shared "claude" tmux session so it survives SSH disconnects. Use only when the user runs /move-chat.
disable-model-invocation: true
---

# Move chat

1. Run `claude-sessions move`.
   - Already in the shared session: say so and stop.
   - In another tmux session: it moves the window across without restarting. Report where it is now.
2. If it says this conversation runs outside tmux, the user's /move-chat is their go-ahead to restart it. Run:
   ```
   claude-sessions move --restart --yes
   ```
   It stops this process two seconds later and resumes the same conversation, with its history and Remote Control on, in a new window of the shared session. End your turn with one short line: the conversation continues in tmux, attach with `claude-sessions attach`, and the Claude app shows it under the same name.

Don't run anything after step 2.
