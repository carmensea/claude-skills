# How skill-sync works

Sync needs no conversation and no model tokens: it is a shell script run by a hook, a timer, or you.

## Update policy (per machine)

Each machine decides how verified updates are applied. Set `update_policy` in `~/.config/claude-skills/config`, with `bootstrap --update-policy`, or for one command with `CLAUDE_SKILLS_UPDATE_POLICY`.

| Policy | Finds and verifies updates | Applies them | Good for |
|---|---|---|---|
| `approve` (default) | automatically: at session start and on the timer | only when you run `skill-sync apply <commit>` | laptops and desktops you use directly |
| `auto` | automatically | automatically, as soon as every new commit verifies | unattended servers |
| `manual` | only when you run `skill-sync sync` (no automatic network access) | only with `skill-sync apply <commit>` | offline or tightly controlled machines |

An unknown value falls back to `approve` and says so. Under every policy, an update with any commit not signed by a trusted key is refused and never offered for approval.

### Approving an update

```
skill-sync review          # current version, the waiting update, each commit with its signer, files changed,
                           # and which changed files are code that runs on this machine
skill-sync review --diff   # the same plus the full diff
skill-sync apply 1a2b3c4d5e6f      # the commit shown by review; asks you to confirm in the terminal
```

`apply`:
- checks the signatures again
- fast-forwards to exactly the commit you name, even if newer commits have arrived since you reviewed
- then links skills and commands.

It refuses to run without a terminal unless you pass `--yes`. Claude conversations are told about waiting updates once and told not to apply them, so the confirmation stays yours. The code in the checkout, including the hook that runs at every session start, is always the version you last approved.

### Rolling back

```
skill-sync rollback                 # list earlier versions with their signers
skill-sync rollback 1a2b3c4d5e6f    # go back to that version on this machine; asks you to confirm
```

`rollback` works offline and only on this machine. It refuses unless:
- the version is older than the current one
- every commit up to and including it is signed by a key this machine trusts *today*, so a key you have since revoked can't be rolled back to
- the current version is on `origin/main`, so nothing unpushed is lost.

It then pins the machine there: even under `auto`, newer verified updates are shown as waiting instead of applied. `skill-sync apply <commit>` moves forward again and clears the pin. To undo a bad change for every machine, push a signed revert instead.

## When it runs

| Trigger | Where | Notes |
|---|---|---|
| SessionStart hook | every machine (unless `manage_hook=no`) | quick (6-second fetch limit); tells the conversation about changes, new warnings and updates waiting for approval |
| `skill-sync.timer` | Linux | every 15 minutes, plus 3 minutes after boot; needs linger to run while you are logged out |
| `skill-sync` | by hand | `--dry-run` previews |

## What a run does

1. Takes a lock (one run at a time; a lock left by a dead process is cleared).
2. Fetches `origin/main` unless the policy is `manual` and the run is automatic. Offline or slow is fine: it carries on with the local copy.
3. Checks the update: the checkout must be on `main`, have no uncommitted changes and no unpushed or diverged commits, and **every** new commit must verify against `~/.config/claude-skills/allowed_signers`. Any failure leaves the last good commit in place and is reported.
4. `auto`: fast-forwards to exactly the verified commit. `approve` / `manual`: records it as waiting for approval.
5. Links every `skills/own/*` and `skills/adapted/*` that has a `SKILL.md` into `~/.claude/skills/`, and every executable in `bin/` into `~/.local/bin/`.
6. Fetches enabled pinned external skills at their exact commit and links them (see EXTERNAL.md).
7. Removes links it made whose skill is gone from the repo.
8. Merges `config/settings.managed.json` (our hook) into `~/.claude/settings.json`, keeping everything else. With `manage_hook=no` it adds nothing and removes only a hook it added before.
9. Records the result in `~/.local/state/claude-skills/state.json`.

## What it never does

- Replace or delete a skill, command or link it did not create. Clashes are reported as "already exists and is not managed".
- Touch `~/.claude/skills/synced/` (claude.ai account skills, managed by Claude itself) or `.trash/`.
- Write any setting except the hooks listed in `settings.managed.json`, or any setting at all with `manage_hook=no`. It never claims a hook you added yourself, even an identical one. A symlinked `settings.json` stays a symlink. An invalid `settings.json` is reported and never rewritten. It never reads or writes credentials, `~/.claude.json`, `.credentials.json`, sessions, transcripts, memory, history or `env`.
- Install or upgrade a plugin, or move an external pin.
- Run code from an external repository, or from an unverified commit.
- Use sudo.

## Commands

```
skill-sync                 # sync now (applies only under the auto policy)
skill-sync --dry-run       # show what would change
skill-sync review [--diff] # an update waiting for approval
skill-sync apply <commit>  # approve and apply it (also clears a rollback pin)
skill-sync rollback [<c>]  # list earlier trusted versions, or go back to one and pin it
skill-sync status          # policy, versions, pending update, last run, last refusal, timer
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
| `verified update(s) waiting for approval` | `skill-sync review`, then `skill-sync apply <commit>` |
| `applying needs your confirmation` | run `apply` in a terminal (or pass `--yes` in a script) |
| `linger is off` | the timer only runs while someone is logged in; an admin can enable linger |
