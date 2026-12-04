# Signing keys

Every commit is signed with an SSH key. Each machine keeps its own list of trusted public keys in `~/.config/claude-skills/allowed_signers`, outside the repo, so a push can never change which keys a machine trusts. Sync applies an update only if every new commit verifies against that list; otherwise it stays on the last good commit and says so.

Each machine gets its own key. Private keys never leave the machine they were made on; only public lines are copied between machines.

## On each machine

1. Create a signing key, separate from the key you use to log in to GitHub:
   ```
   ssh-keygen -t ed25519 -C "claude-skills signing ($(hostname -s))" -f ~/.ssh/claude-skills-signing
   ```
   - **Laptop:** use a passphrase. On macOS, store it in the keychain with `ssh-add --apple-use-keychain ~/.ssh/claude-skills-signing`.
   - **Server where an agent commits unattended:** no passphrase (`-N ''`). The account's file permissions are the protection; see SECURITY.md.
2. Print this machine's trust line. The first word, the principal, is just a label:
   ```
   echo "$(hostname -s) namespaces=\"git\" $(cut -d' ' -f1,2 ~/.ssh/claude-skills-signing.pub)"
   ```
3. Put the trust lines of **every** machine that publishes changes into `~/.config/claude-skills/allowed_signers` on **every** machine:
   ```
   mkdir -p ~/.config/claude-skills
   $EDITOR ~/.config/claude-skills/allowed_signers
   ```
   A machine that only receives updates doesn't need a key of its own, just the list.
4. Run `bin/bootstrap`. It configures the checkout to sign automatically (`gpg.format=ssh`, `user.signingkey`, `commit.gpgsign=true`) when `~/.ssh/claude-skills-signing.pub` exists. Use `CLAUDE_SKILLS_SIGNING_KEY=/path/to/key` for another path.
5. Optional: add each public key to GitHub as a **Signing key** (Settings → SSH and GPG keys → New SSH key → Key type: Signing key), so GitHub shows "Verified". Sync doesn't rely on GitHub.

## Adding a machine later

Create its key (step 1), append its trust line to `allowed_signers` on all existing machines, and copy the full list to the new one. Until the other machines trust it, they refuse its commits, and `skill-sync status` shows this as "last refused".

## Checking

```
skill-sync verify            # every commit in the checkout
git log --show-signature -1  # the latest commit
skill-sync status            # shows "last refused" if an update was rejected
```

## Rules and edge cases

- **Don't edit files on github.com.** Web commits are signed by GitHub's own key, which isn't in your list, so every machine refuses them and everything after them.
- **A refused update.** `skill-sync status` names it. Check the content, then re-sign it on a trusted machine (for example `git rebase --exec 'git commit --amend --no-edit -S' <last-good>`) and force-push.
- **Don't use `valid-before` to retire a key.** Git checks it against the commit date, which the signer writes, so whoever holds the old key can backdate new commits. Use a checkpoint (below).

## Checkpoints, rotating and revoking keys

`~/.config/claude-skills/trusted_commits` (local, never synced) lists commits you vouch for, one full 40-character id per line; `#` lines and text after the id are comments. A checkpoint and everything before it are trusted by commit id, which covers the whole history before it, so no signature is needed there. Every commit after a checkpoint must still be signed by a key in your current `allowed_signers`. `skill-sync verify`, `review`, `apply` and `rollback`, and the checkpoint check in VERIFY.md, all use it.

**Rotating a key you still control** (a routine change):
1. Make the new key and add its trust line on every machine.
2. Sign the next commit with the new key and push it.
3. On every machine, add the last commit signed by the old key to `trusted_commits`, then delete the old key's line. `skill-sync verify` should still pass.

**Revoking a key that may be compromised:**
1. On a machine you trust, find the last commit you reviewed yourself: `skill-sync status` shows "last good". On a machine with `update_policy=approve`, that's the version you last applied.
2. On every machine, delete the key's line from `allowed_signers` and add that commit id to `trusted_commits`. Copy the id from the trusted machine (by hand, or over your own SSH login), never from the repository or a message.
3. Everything the revoked key signed after the checkpoint is now refused: as updates, by `rollback`, by `verify` and by the VERIFY.md check. Nothing it signed is trusted unless it is at or before a commit you vouched for.
4. If `origin/main` already has commits after the checkpoint signed by the revoked key, reset it from the trusted machine: `git push --force-with-lease origin <checkpoint>:main`. Then add new work on top, signed by a trusted key. Machines that never applied the bad commits move forward normally. A machine that did apply them shows "diverged": re-clone it, run the checkpoint check from VERIFY.md, then bootstrap.
5. Give the affected machine a new key only after its account is clean, and check the new key's fingerprint the same way as the first one.
