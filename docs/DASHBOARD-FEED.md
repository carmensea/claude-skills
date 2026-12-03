# Feeding a dashboard

`claude-sessions feed` prints a sanitized JSON summary of the conversations on this machine, meant for a status dashboard. For each conversation it includes:
- the name and project folder name (not the full path)
- the status and tmux window
- whether it runs in tmux
- its age in minutes.

It never includes transcripts, prompts, session IDs or full paths.

```
claude-sessions feed                        # print to stdout
claude-sessions feed --out /some/dir/claude.json   # write atomically to a file
```

## Pattern for a dashboard running as another user

1. An admin creates a folder that the Claude account can write to and the dashboard's account can read:
   ```
   sudo install -d -o <claude-user> -g <dashboard-group> -m 0750 /srv/claude-feed
   ```
2. The Claude account refreshes it every minute with a user timer or cron entry. No sudo is needed:
   ```
   claude-sessions feed --out /srv/claude-feed/claude.json
   ```
3. The dashboard serves that file read-only. If it is missing, it shows an empty list.

Keep the dashboard read-only and bound to localhost or a private network. Actions such as attach, close and resume belong in a terminal or the Claude app. That way, a dashboard bug can't end a conversation.
