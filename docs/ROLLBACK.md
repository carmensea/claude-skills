# Undoing things

| To undo | Run | Effect |
|---|---|---|
| Everything bootstrap did | `~/projects/claude-skills/bin/bootstrap --uninstall` | removes the bashrc block, our `~/.tmux.conf` line or file, our hook, skill and command links, and the timer. Backups are kept next to edited files. |
| Only sync | `skill-sync uninstall` | hook, links and timer removed; settings keep everything else |
| Automatic updates on this machine | set `update_policy=approve` (or `manual`) in `~/.config/claude-skills/config` | updates wait for `skill-sync apply` |
| The hook in settings.json | set `manage_hook=no` in the same file, then `skill-sync` | our hook is removed; nothing else in settings.json changes |
| Only the timer | `systemctl --user disable --now skill-sync.timer` | the hook still syncs at session start |
| Only auto-attach | `touch ~/.no-auto-tmux` (temporary) or `bootstrap --uninstall` | |
| A bad commit, on one machine, right now | `skill-sync rollback` (lists versions), then `skill-sync rollback <commit>` | that machine goes back to an earlier version whose whole history is trusted, and stays pinned there until `skill-sync apply <commit>`. Works offline. |
| A bad commit, for every machine | revert it in a new signed commit and push | machines move forward to the revert (approve machines after you apply it) |
| settings.json | copy back a backup from `~/.local/state/claude-skills/backups/` | |
| An `adopt` into the shared session | `tmux move-window -s claude:<window> -t <session>:` | the window moves back without restarting |

Nothing in this repo deletes transcripts, the registry or keys. `claude-sessions forget` only drops a registry entry.
