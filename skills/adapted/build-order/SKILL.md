---
name: build-order
description: Use for "/build-order", "break this into tickets", "make a build order", "decompose this feature", or when an approved plan (for example from research-spike) must become dependency-aware, worker-ready tasks. Produces ticket contracts and a typed dependency graph leveled into waves with a critical path, validates it, and renders a review page.
argument-hint: <plan file or feature>
---

# Build order

Turns an approved plan into tickets that several agents can work on in parallel without stepping on each other. Input: a requirements doc and a plan. Output: a planning pack ([references/planning-pack.md](references/planning-pack.md)), a review page, and optionally issues in a tracker.

Where to write: `docs/plans/<slug>/` in the project when it is writable, else `~/.local/state/build-order/<project>/<slug>/`.

## 1. Cut tickets at real boundaries

An executable ticket has one owning agent, one coherent outcome, one review boundary, and leaves the repository green. Split work with several independently shippable outcomes or its own internal phases. Merge items that share one root cause, one write surface and one verification.

Every ticket is worker-ready for a less capable agent: exact files, module and function names, a pattern to copy, one worked data example, and acceptance as checkable items. A named reuse target that doesn't exist is a defect.

Complexity is size and uncertainty only: 1 a known local pattern; 2 one component, a few files; 3 one bounded area with a new contract; 4 cross-area or highly uncertain (split it unless indivisible); 5 irreducible cross-system risk, with a written reason.

## 2. Model the graph

- `depends_on`: only true prerequisites.
- `serializes_with`: tickets that edit the same files (a conflict, not an order).
- `suggested_after`: advisory order.
- `contains`: feature → epic → ticket.
- gates: outside constraints (a decision, an approval, a release).

Design for parallelism: start with a skeleton/contracts ticket so later tickets each own their files. Separate building a piece from integrating it. Include an integration capstone from the start, reachable from every release-required ticket. Parallel tickets in one repository run in separate git worktrees (`claude-sessions spawn <project> -w <ticket-id>`).

## 3. Level and validate

Compute the wave profile (how many tickets are ready together) and the critical path. Compare the widest wave with the real number of agents. Check mechanically: no cycles, no orphans, no dependency on a missing ticket, every ticket has owned files and acceptance. Then review the pack adversarially, with a fresh subagent if available, and record what was found and fixed.

## 4. Discovery policy

Write down before hand-off: acceptance blockers may become new tickets; review findings go back to the owning ticket; nice-to-haves go to a deferred list. Execution must not grow an open-ended backlog.

## 5. File and review

- Tracker: if the project uses GitHub Issues and `gh` is available and logged in, file tickets with their dependencies and record the numbers in `graph.json`. Otherwise the pack itself is the tracker.
- Review page: render a small self-contained HTML page from `graph.json` (wave table, highlighted critical path, per-ticket rows with lane, complexity, dependencies and status) and publish it as a private artifact when the artifacts connector is available, or save it next to the pack. Regenerate it when the plan changes.
