# Security model

| Risk | Control |
|---|---|
| A push to the repo runs code on every machine, because the SessionStart hook executes `bin/skill-sync` from the checkout | Machines apply only updates whose every new commit is signed by a key in their own `allowed_signers`, kept outside the repo. Unverified commits never reach the working tree. |
| A trusted key is misused, or a trusted machine pushes something you didn't expect | On machines with `update_policy=approve` (the default) nothing is applied until you run `skill-sync review` and `skill-sync apply <commit>` in a terminal. Until then, the code that runs, including the session-start hook, stays the version you last approved. |
| Running a fresh clone's scripts before trusting it | VERIFY.md: a git-only check of every commit and every file, before any repository script runs. |
| A stolen GitHub login, a malicious pull request merged on the web, or a web-UI edit | Those commits aren't signed by a trusted key, so every machine refuses them. |
| A compromised machine | Its key signs commits that the others accept: automatically on `auto` machines, after your review on `approve` machines. Revoke it by deleting its line from every other machine's `allowed_signers` (see below). |
| A force-push that rewrites history | Machines only fast-forward. A rewritten `main` shows as "diverged" and is never applied. |
| Third-party skills and plugins | Pinned to full commit hashes and reviewed before being enabled. Sync copies them but never executes them, and never installs plugins. |
| Secrets leaking into the repo | Sync never reads or writes credentials, `~/.claude.json`, transcripts, memory, history or `env`. Machine settings live in `~/.config/claude-skills/`, which isn't synced. Don't commit anything machine-specific (CLAUDE.md). |
| Permission escalation | `/spawn`, resume and move never add permission flags and never inherit them from the calling conversation. The folder-trust prompt is answered only when you pass `--trust`. Nothing needs sudo. |
| Remote Control | Anyone signed in to your Claude account can drive these conversations. The operating-system account they run under is the boundary, so run them under an account without sudo or docker access if you can. |
| Dashboards | Only the sanitized `claude-sessions feed` is meant to leave the account (DASHBOARD-FEED.md). |

## If a machine or its account is compromised

Anyone with that account can sign with its key and push with its credentials. Assume both are gone.

1. Remove its push key from GitHub: the repository's deploy key, or the account SSH key.
2. Revoke its signing key with a checkpoint (SIGNING.md, "Revoking a key that may be compromised"). This keeps the history you already reviewed, by commit id, and never trusts anything new from the revoked key.
3. Read `git diff <checkpoint> origin/main` on the trusted machine before resetting or building on `main`.

`allowed_signers` can't safely say "trust this key only before date X": the commit date is written by the signer, so a stolen key can backdate. Checkpoints are commit ids, which can't be forged.

## What `update_policy=approve` actually protects

**It protects against changes from outside the machine.** Updates reach a machine only through `git fetch` into `origin/main`, which never changes the working tree or runs code. They are applied only by `skill-sync apply <commit>`, run by someone on that machine. Neither GitHub, another machine, nor a stolen signing key can make an `approve` machine run new code without that step. Signatures and checkpoints decide what *can* be applied. The policy decides *who* applies it.

**It does not protect against code already running as you on that machine.** Anything that can run commands as your user can apply updates without asking you, so the policy isn't a barrier between you and your own processes. That includes a Claude conversation allowed to run shell commands, a project's hooks, and any other script. Each of these works:

| Bypass | Why it works |
|---|---|
| `skill-sync apply <commit> --yes` | `--yes` exists for scripts; the terminal check only asks whether the caller has a terminal, and a program can create one |
| editing `update_policy` in `~/.config/claude-skills/config`, or `allowed_signers` | they're your files |
| `git merge` or editing files in the checkout | the hook runs whatever is in the checkout |
| `CLAUDE_SKILLS_SIGNERS=/some/file` | points verification at another trust list (one inside the repo is refused) |

`CLAUDE_SKILLS_UPDATE_POLICY` can only make the policy stricter, so a project's `env` setting can't quietly turn an `approve` machine into `auto`. That's a guard against mistakes, not a barrier: anything that can set it can also edit your config.

What limits Claude on the machine is Claude Code's permission system, not this repo. The instruction in the skill-sync skill not to run `apply` is advice the model follows, not enforcement. On a laptop:
- don't allow-list broad shell access
- keep the default permission mode, so each command is shown before it runs
- add these deny rules to `~/.claude/settings.json` as a second line of defense:
  ```json
  "permissions": { "deny": ["Bash(skill-sync apply:*)", "Bash(skill-sync rollback:*)", "Edit(~/.config/claude-skills/**)", "Write(~/.config/claude-skills/**)"] }
  ```
  Deny rules match command prefixes, so they catch the plain command but not every way of writing it.

For a hard boundary, the checkout and `~/.config/claude-skills` would have to belong to another OS account that Claude's account can't write to. This repo doesn't set that up.

## Recommendations

- On servers, push with a per-repository deploy key rather than an account-wide SSH key. An account key can push to every repository you own. To switch a checkout without touching anything else:
  1. Create a key: `ssh-keygen -t ed25519 -N '' -f ~/.ssh/deploy_<repo>`.
  2. Add a `Host github-<repo>` block to `~/.ssh/config` with `HostName github.com`, `IdentityFile ~/.ssh/deploy_<repo>` and `IdentitiesOnly yes`.
  3. Add the public key to the repository's deploy keys with write access.
  4. Test with `git push --dry-run git@github-<repo>:<owner>/<repo>.git main`.
  5. Switch with `git remote set-url origin git@github-<repo>:<owner>/<repo>.git`.

  Remove the account key from GitHub only after every repository has worked without it for a while.
- Protect `main` on GitHub with a rule that blocks force-pushes and deletion. Machines already refuse rewritten history, but the rule keeps the shared copy intact too.
- A machine that runs unattended agents can use `update_policy=auto` for itself, but keep `approve` on the machines you use directly. Then a stolen server key can't change your laptop without your review.
- A signing key without a passphrase (for unattended commits) is only as safe as the account holding it. Use a passphrase on laptops.
- Run `tests/run.sh` and read the diff of any change to `bin/` or `skills/*/scripts/` before signing it. Signatures prove who committed a change, not that the change is safe.

## Reporting

Open a GitHub issue for bugs. For a security problem, use a private security advisory on the repository instead of a public issue.
