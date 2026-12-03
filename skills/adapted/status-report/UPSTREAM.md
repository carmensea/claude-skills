# Provenance: status-report

Adapted from `status-report` in https://github.com/its-everdred/skills at 3b5edd83278f181ee9622d609228600dc481a21f (MIT, © 2026 everdred).

What changed:
- `assets/status-page.html`: the Google Fonts stylesheet is removed and system fonts are used, so the page makes no third-party requests. Otherwise unchanged; it already skips empty sections.
- `references/report-schema.md`: unchanged. Budgets and models stay optional and are normally left out.
- SKILL.md: data lives in `~/.local/state/status-report/<project>/` so it works in projects the user cannot write to; gathering reads git, `claude-sessions list` and project files instead of an orchestrator; Codex publishing dropped.
