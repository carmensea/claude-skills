# Provenance: skill-sync

Adapted from `skill-sync` in https://github.com/its-everdred/skills at 3b5edd83278f181ee9622d609228600dc481a21f (MIT, © 2026 everdred).

Kept: link-only installs that never replace a real directory, fast-forward-only pulls on a clean `main`, a python3 timeout fallback for macOS, a SessionStart hook.

Added:
- Signature verification of every incoming commit against an allowed-signers file kept outside the repo; refusals keep the last good version.
- A lock with stale-lock recovery, `--dry-run`, `status`, `doctor`, `verify`, `upstream-check`, `install` and `uninstall`.
- Hook merging that records which commands it owns, so uninstall removes only those; settings are backed up first.
- A systemd user timer for Linux.
- Pinned external skills from `external/manifest.json`, fetched at a full commit hash and never executed.
- Session-start warnings only when they change.

Dropped: Codex and `~/.agents/skills` targets, the global CLAUDE.md link, `remind` integration (backlog).
