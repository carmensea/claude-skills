# How skill-sync works

Sync needs no conversation and no model tokens: it is a shell script run by a hook, a timer, or you.

## When it runs

| Trigger | Where | Notes |
|---|---|---|
| SessionStart hook | every machine | quick (6-second fetch limit); tells the new conversation only about changes and new warnings |
| `skill-sync.timer` | Linux | every 15 minutes, plus 3 minutes after boot; needs linger to run while you are logged out |
| `skill-sync` | by hand | `--dry-run` previews |

## What a run does

1. Takes a lock (one run at a time; a lock left by a dead process is cleared).
2. Fetches `origin/main`. Offline or slow is fine: it carries on with the local copy.
3. Updates the checkout only if it is on `main`, has no uncommitted changes, has no unpushed or diverged commits, and **every** new commit verifies against `~/.config/claude-skills/allowed_signers`. Then it fast-forwards to exactly the verified commit. Any failure leaves the last good commit in place and is reported.
4. Links every `skills/own/*` and `skills/adapted/*` that has a `SKILL.md` into `~/.claude/skills/`, and every executable in `bin/` into `~/.local/bin/`.
5. Fetches enabled pinned external skills at their exact commit and links them (see EXTERNAL.md).
6. Removes links it made whose skill is gone from the repo.
7. Merges `config/settings.managed.json` (our hooks) into `~/.claude/settings.json`, keeping everything else.
8. Records the result in `~/.local/state/claude-skills/state.json`.

## What it never does

- Replace or delete a skill, command or link it did not create. Clashes are reported as "already exists and is not managed".
- Touch `~/.claude/skills/synced/` (claude.ai account skills, managed by Claude itself) or `.trash/`.
- Write any setting except the hooks listed in `settings.managed.json`. It never reads or writes credentials, `~/.claude.json`, `.credentials.json`, sessions, transcripts, memory, history or `env`.
- Install or upgrade a plugin, or move an external pin.
- Run code from an external repository, or from an unverified commit.
- Use sudo.

## Commands

```
skill-sync                 # sync now
skill-sync --dry-run       # show what would change
skill-sync status          # versions, last run, last refusal, timer
skill-sync doctor          # dependency and configuration checks
skill-sync verify          # check every commit's signature
skill-sync upstream-check  # are pinned third-party sources behind upstream? (read-only)
skill-sync install         # hook + links + timer (bootstrap calls this)
skill-sync uninstall       # remove only what install and sync added
```

Timer logs on Linux: `journalctl --user -u skill-sync.service`.

## Troubleshooting

| Message | Meaning |
|---|---|
| `uncommitted changes ... not updating` | commit, stash or discard local edits; updates resume by themselves |
| `not signed by a trusted key` | an update was refused; see SIGNING.md |
| `already exists and is not managed` | a same-named skill came from elsewhere; rename one of them |
| `local commits not pushed yet` | push them; nothing is lost |
| `linger is off` | the timer only runs while someone is logged in; an admin can enable linger |
