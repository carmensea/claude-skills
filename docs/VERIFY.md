# Verify a clone before running anything from it

Cloning runs no code from the repository: git creates `.git/config` itself and never copies hooks. Before you run any script from a fresh clone, including `bin/bootstrap` and `bin/skill-sync`, check it with git alone. You need `~/.config/claude-skills/allowed_signers` first (SIGNING.md).

<!-- verify-command:start -->
```sh
cd ~/projects/claude-skills &&
git -c gpg.ssh.allowedSignersFile="$HOME/.config/claude-skills/allowed_signers" log --format='%G? %h %GS %s' |
  awk '{ print } $1 != "G" { bad++ }
       END { if (bad || NR == 0) { print "STOP: " bad+0 " commit(s) not signed by a trusted key. Run nothing from this clone."; exit 1 }
             print "OK: all " NR " commits are signed by trusted keys." }' &&
git status --porcelain --ignored | awk '{ print }
       END { if (NR) { print "STOP: files differ from the verified commits."; exit 1 }
             print "OK: the files match the verified commits." }'
```
<!-- verify-command:end -->

Read the output, not just the last line. Each commit is listed as `<status> <commit> <signer> <subject>`:

| Status | Meaning |
|---|---|
| `G` | good signature from a key in your `allowed_signers`; the signer column shows its name |
| `U` | validly signed, but by a key you don't trust |
| `N` | not signed, or `allowed_signers` is missing |
| `B`, `E`, `X`, `Y`, `R` | bad, unverifiable, expired or revoked |

Anything but `G` stops the check. So does any file that differs from the verified commits. `--ignored` also catches files that `.gitignore` hides.

Why this is enough to trust the scripts:
- Every commit, not only the newest, must be signed by a key you chose. A clone holds the whole history, so one bad commit anywhere fails the check.
- The files on disk are checked out from those commits, and the second check proves nothing else is there.
- The only programs involved are git, `ssh-keygen` (which git calls to check SSH signatures) and `awk`.

The same check later: `skill-sync verify`, which checks every commit, and `skill-sync review`, which checks an update waiting for approval.
