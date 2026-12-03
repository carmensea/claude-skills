# Undoing things

| To undo | Run | Effect |
|---|---|---|
| Everything bootstrap did | `~/projects/claude-skills/bin/bootstrap --uninstall` | removes the bashrc block, our `~/.tmux.conf` line or file, our hook, skill and command links, and the timer. Backups are kept next to edited files. |
| Only sync | `skill-sync uninstall` | hook, links and timer removed; settings keep everything else |
| Only the timer | `systemctl --user disable --now skill-sync.timer` | the hook still syncs at session start |
| Only auto-attach | `touch ~/.no-auto-tmux` (temporary) or `bootstrap --uninstall` | |
| A bad commit that was applied | revert it in a new signed commit and push | machines move forward to the revert |
| settings.json | copy back a backup from `~/.local/state/claude-skills/backups/` | |
| An `adopt` into the shared session | `tmux move-window -s claude:<window> -t <session>:` | the window moves back without restarting |

Nothing in this repo deletes transcripts, the registry or keys. `claude-sessions forget` only drops a registry entry.
