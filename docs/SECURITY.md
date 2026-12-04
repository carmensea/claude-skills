# Security model

| Risk | Control |
|---|---|
| A push to the repo runs code on every machine, because the SessionStart hook executes `bin/skill-sync` from the checkout | Machines apply only updates whose every new commit is signed by a key in their own `allowed_signers`, kept outside the repo. Unverified commits never reach the working tree. |
| A trusted key is misused, or a trusted machine pushes something you didn't expect | On machines with `update_policy=approve` (the default) nothing is applied until you run `skill-sync review` and `skill-sync apply <commit>` in a terminal. Until then, the code that runs, including the session-start hook, stays the version you last approved. |
| Running a fresh clone's scripts before trusting it | VERIFY.md: a git-only check of every commit and every file, before any repository script runs. |
| A stolen GitHub login, a malicious pull request merged on the web, or a web-UI edit | Those commits aren't signed by a trusted key, so every machine refuses them. |
| A compromised machine | Its key signs commits that the others accept. Revoke it by deleting its line from every `allowed_signers`. |
| Third-party skills and plugins | Pinned to full commit hashes and reviewed before being enabled. Sync copies them but never executes them, and never installs plugins. |
| Secrets leaking into the repo | Sync never reads or writes credentials, `~/.claude.json`, transcripts, memory, history or `env`. Machine settings live in `~/.config/claude-skills/`, which isn't synced. Don't commit anything machine-specific (CLAUDE.md). |
| Permission escalation | `/spawn`, resume and move never add permission flags and never inherit them from the calling conversation. The folder-trust prompt is answered only when you pass `--trust`. Nothing needs sudo. |
| Remote Control | Anyone signed in to your Claude account can drive these conversations. The operating-system account they run under is the boundary, so run them under an account without sudo or docker access if you can. |
| Dashboards | Only the sanitized `claude-sessions feed` is meant to leave the account (DASHBOARD-FEED.md). |

## Recommendations

- On servers, push with a per-repository deploy key rather than an account-wide SSH key.
- A signing key without a passphrase (for unattended commits) is only as safe as the account holding it. Use a passphrase on laptops.
- Run `tests/run.sh` and read the diff of any change to `bin/` or `skills/*/scripts/` before signing it. Signatures prove who committed a change, not that the change is safe.

## Reporting

Open a GitHub issue for bugs. For a security problem, use a private security advisory on the repository instead of a public issue.
