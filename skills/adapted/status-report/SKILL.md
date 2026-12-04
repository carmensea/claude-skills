---
name: status-report
description: Use when the user says "/status-report", asks "where are we", "status report", "what's in flight", "catch me up", or wants a debrief after time away. Writes a report since the last one at three horizons (now, the current milestone, a roadmap that keeps parked work visible) with numbered questions, and appends it to one persistent private page the user can open from their phone.
argument-hint: [project]
---

# Status report

A report lets someone who has been away catch up in a minute and unblock the work with one line. Every claim comes from something just read, never from memory. Every report goes on the same page.

## 1. Find the previous report

Status data lives outside the project, so it also works in read-only projects:
`~/.local/state/status-report/<project>/` holds `reports.json`, `page` (the page's slug and URL) and `media/`.
If the project is writable and already has `.status/`, use that instead.

Read the newest report first. It sets the window (since its time), the follow-ups (each earlier question, risk and "next" item gets an outcome: done, still open, dropped) and the baseline for progress ("3/7 → 5/7"). With no earlier report, the window is the last 24 hours or since the last debrief the project records.

If the page has an `answers` store, read it first and act on every answer to an earlier report. A note there is the user's own words.

## 2. Gather (read, don't recall)

| Topic | Read |
|---|---|
| Shipped | commits and merges in the window (`git log --since`), deploys, what's live. Merged is not shipped. |
| In flight | running conversations (`claude-sessions list`), open branches and worktrees, the project's tracker or TODO files |
| Goal | the user's stated goal and deadline, against what is open on its critical path |
| Issues | failures, repeated errors and process problems in the window, with cause and fix |
| Backlog | parked and low-priority items, with when they were last touched |
| Questions | decisions only the user can make: spend, accounts, taste, priority, approvals |

Leave out budgets and model routing unless the project actually meters them.

## 3. Write three horizons

- **Short (now), at most 6 lines.** The verdict (on track / at risk / off track) and the one reason that decides it. What changed since the last report. The questions.
- **Medium (this milestone).** Progress per must-have as done/total from observable signals, or `—`. Shipped work, with screenshots only where it is visual. In flight and issues.
- **Long (roadmap).** Projects, features and tickets by lane and expected time, including parked items, muted and with their age.

Questions: at most 5, each with fixed answers (`yes / no`, `A / B / C`, `punt`), the default first, and what happens without an answer. Also give the one-line reply form (`1 yes 2 B 3 punt`) for chat.

Use plain words. Leave out anything without news. Schema: [references/report-schema.md](references/report-schema.md).

## 4. Publish to the one page

1. Append the new report to `reports.json`. Never rewrite an earlier report; correct one only with a note.
2. Put images under `media/<YYYY-MM-DD>/`, at most about 6, at most 720 px wide.
3. Publish [assets/status-page.html](assets/status-page.html) as `index.html` with `reports.json` and the new media, always to the same page:
   - **Claude artifacts connector available:** the publishing tool may refuse files outside the working folder, so copy the page files to your temporary or scratch folder first and publish the copies. First time, create a private artifact with these files and save its slug and URL to `page`. Later, republish to that slug with the updated `reports.json` and new media only. For the answers form, the page needs a database: check `describe_capabilities` first; without one the page hides the submit button and the one-line reply is the answer path.
   - **Otherwise:** write the same files to `~/.local/state/status-report/<project>/site/`, which opens in a browser.
4. In chat, send the short horizon and its questions, then the page link.

Pages are private to the user unless they share them.
