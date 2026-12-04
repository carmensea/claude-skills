---
name: research-spike
description: Use for "/research-spike", "spike this", "research every ticket", or before implementing large multi-ticket work. Settles scope with the user one question at a time, grounds every outside question in prior art with deep-research, plans the architecture, hands the plan to build-order, then deep-dives every ticket in parallel and writes specs a weaker implementer can follow.
argument-hint: <idea or tickets:<plan folder>>
---

# Research spike

Turns an idea, or an existing ticket set, into researched, implementation-ready tickets. Two halves: **scope** (with the user) and **deep dives** (in parallel, without the user).

Arguments: a request in plain words, or `tickets:<planning pack folder>` to skip to the deep dives.
Where to write: `docs/research/<spike>/` in the project when writable, else `~/.local/state/research-spike/<project>/<spike>/`.

## 1. Scope with the user

1. Let the user describe the idea freely. Extract facts silently. Then ask clarifying questions **one at a time**, only where the answer changes scope, behaviour, success criteria or what is built first. Recommend an answer with each question. Never re-ask what they already said.
2. Write `requirements.md`, marking each item: decided by the user, proposed default, or open.
3. **Prior art before planning.** List every question the plan rests on that the codebase cannot answer: how others solve it, protocol or API guarantees, library choices, known failure modes. Run the `deep-research` skill on them, grouped into a few topics. Its name may carry a prefix (for example `anthropic-skills:deep-research`). If no such skill is available, research with web search and fetch under the same rules (primary sources, cite every claim, mark anything unverified) and say in the requirements that deep-research was not used. Save each report as `prior-art/<topic>.md` and note in the requirements which decision each finding supports or changes. Skip only when there is no outside question, and say so.
4. Plan: architecture, implementation units, dependencies, risks. Use a Plan subagent (or plan mode) grounded in the code; cite the prior-art report behind each outside-evidence decision. Write `plan.md`.

If the compound-engineering plugin is installed and enabled, `ce-brainstorm` and `ce-plan` may replace steps 1 and 4. It is optional.

## 2. Build order

Load `build-order` with `requirements.md` and `plan.md`.

## 3. Deep-dive every ticket, in parallel

Without being asked, before any implementation starts:

1. One research subagent per implementation ticket, all at once. Skip tickets that are themselves research.
2. Each agent reads the requirements, the prior-art reports, the code and data its ticket touches and its neighbours' contracts. It records questions for the user with a recommended default instead of asking. It runs `deep-research` only on outside questions the spike's reports don't answer. It writes `tickets/<id>-research.md` with the sections in [references/research-doc.md](references/research-doc.md).
3. Give each agent only the context its ticket needs.

## 4. Weave

When a lane's research lands, reconcile contradictions across tickets (names, contracts, data formats). Write `spec/<area>.md` as the final design for that area. Rewrite each ticket to point at its research doc and spec section, with acceptance as checkable items. Questions the research raised go to the user one at a time with a recommendation; they never block unrelated tickets.

## 5. Write for a weaker implementer

Exact paths and names, no "as appropriate", one obvious next action per unit, test scenarios with expected values. If a ticket still needs judgment, split it or move the judgment into the spec.

## Rules

- Keep private material (transcripts, personal data) out of tickets and docs; refer to it instead.
- Label honestly: decided, proposed default, open, pending evidence. Silence is never approval.
- Outside evidence comes from `deep-research`, never memory: cite the report, or mark the claim "pending evidence".
