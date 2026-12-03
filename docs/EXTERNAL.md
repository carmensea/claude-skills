# Third-party skills, plugins and marketplaces

`external/manifest.json` lists everything third-party we have looked at, whether or not it is used:

- `upstreams`: repositories our adapted skills came from, at the commit we reviewed, with what we adapted and what we skipped and why.
- `marketplaces` and `plugins`: Claude Code plugin sources. Recorded with version and commit; `enabled` says whether we use them. Sync never installs plugins, because `claude plugin install` cannot pin a commit. Install an enabled plugin by hand after reviewing it, and compare its version with the manifest.
- `skills`: pinned skill sources that sync installs when `enabled` is true.

## Adding a pinned skill

1. Review the upstream at a specific commit, including every script it ships.
2. Add an entry to `skills`: `name`, `repo`, `ref` (the full 40-character commit hash), `subpath` (the folder holding the skill folders), `license`, `description`, `enabled: true`. Copy the license to `external/licenses/`.
3. Commit (signed) and push. Sync fetches exactly that commit into `~/.local/share/claude-skills/external/<name>@<hash>/` and links each skill. Nothing from it is executed during sync.

## Updating a pin

1. `skill-sync upstream-check` lists pins that are behind, each with a compare link.
2. Read the diff. Then change `ref` in a commit of its own that names what changed upstream.
3. Old pinned copies stay in `~/.local/share/claude-skills/external/` and can be deleted by hand.

## Removing

Set `enabled: false` with a `reason`, or delete the entry. Sync removes the links; the cached copy stays until deleted.
