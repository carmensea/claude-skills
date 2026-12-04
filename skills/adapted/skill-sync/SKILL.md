---
name: skill-sync
description: Use when the user asks to sync skills, check sync status, add or publish a skill to their claude-skills repo, or says a skill isn't showing up on this machine. Runs the skill-sync command that links the repo's skills into ~/.claude/skills after verifying commit signatures.
argument-hint: [sync | status | doctor | upstream-check]
---

# Skill sync

The claude-skills checkout (normally `~/projects/claude-skills`) is the source of truth. `skill-sync` links `skills/own/*` and `skills/adapted/*` into `~/.claude/skills/` and the commands in `bin/` into `~/.local/bin/`. It runs at every session start (hook), every 15 minutes on Linux (systemd user timer), or by hand. Full guide: `docs/SKILL-SYNC.md`.

| Ask | Run |
|---|---|
| Sync now | `skill-sync` (preview: `skill-sync --dry-run`) |
| Why isn't X here / is it working | `skill-sync status`, then `skill-sync doctor` |
| Are pinned third-party sources outdated | `skill-sync upstream-check` (read-only) |
| Is an update waiting / what's in it | `skill-sync review` (`--diff` for the full change) |

Adding a skill:
1. Create `skills/own/<name>/SKILL.md` (or `skills/adapted/<name>/` with an `UPSTREAM.md` naming source, commit, license and changes).
2. Commit it. Commits are signed automatically in this checkout. Push to `main`.
3. Run `skill-sync`. Other machines pick it up at their next session start or timer run. New skills load in the next conversation.

Rules:
- **Never run `skill-sync rollback <commit>` unless the user explicitly asks in this conversation to roll back to that commit.** Listing versions with `skill-sync rollback` (no commit) is fine.
- **Never run `skill-sync apply`, and never pass `--yes`, unless the user explicitly asks in this conversation to apply that specific commit after seeing `skill-sync review`.** On machines with `update_policy=approve` or `manual`, applying is the user's decision. Tell them the command to run in their terminal: `skill-sync apply <commit>`.
- Never change `update_policy` or `manage_hook` in `~/.config/claude-skills/config` on your own.
- A warning like "already exists and is not managed" means a skill with that name was installed some other way. Don't delete it without asking.
- "not signed by a trusted key" means an update was refused and the last good version is still in use. Report it to the user; never weaken verification to get past it.
- Third-party skills are enabled only by a reviewed edit to `external/manifest.json` (a full commit hash), never by installing them directly.
