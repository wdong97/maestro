---
name: pro-eval
description: Assess all ongoing work and the state of the system the way top professionals in each field would, then give the owner a few plain-English lines per lens (data engineering, quant portfolio management, research, risk and returns, engineering management), plus a bottom line and the one number to watch. Use when the owner asks "/pro-eval", "are we making progress", "where are things really", "assess the system", "big picture", "evaluate this like a pro", or says the thread-level status is too detailed to steer by.
---

# pro-eval: where things really are, through each professional's eyes

The owner steers the whole project and cannot track every thread. A list of fixes ("fixes for
Sunday") tells them nothing. They want to know whether the project is moving toward its goal,
judged the way a top professional in each field would judge it, in a few lines each.

This skill is read-only. Do not message threads, change the board or start runs. Use
`orchestrate` to act on what you find.

## The goal you measure against

Measure progress against the project's real goal, not against the task list. For CurrentBase
Finance, the owner set it on 2026-10-29: the system finds early signals and advises the user
from them, so **research comes first**. It must work like a quant portfolio manager with an
analyst team: analysts make testable, scored views across the whole universe; the portfolio
manager turns them into sized buys and sells; risk rules keep losses bounded. Risk work matters,
but it protects the edge. It does not create one.

If the project's memory or AGENTS.md states a newer goal, use that instead, and say so.

## 1. Collect (read-only)

- Live threads: `python3 ~/.claude/skills/metastatus/collect.py --out <scratch>/threads.json`.
  Use your scratchpad. The file holds raw screens, so never put it in a repo or an artifact.
- What landed: `git log --oneline origin/main --since=<last report or 24h>` and open PRs.
- Evidence, not claims: sealed run grades (`data/circuit-runs/grades/`), the book audit's
  scorecard and report, the data fill's report page, study results. Prefer a measured number
  over a thread's summary. If a number is not measured, say "not measured".
- The board, for what is planned versus started.

## 2. Judge each lens

For each lens, answer three questions in plain words: **where it is**, **what is good or wrong
about it in a professional's eyes**, and **the next milestone that actually matters, with a
date or a "weeks away"**.

| Lens | The professional | What they look at |
|---|---|---|
| Data | A senior data engineer | Coverage against the whole universe, correctness against a reference, provenance, cost, and whether the data reaches a live decision yet |
| The portfolio manager (Circuit 2.0) | A quant PM | Whether the formula decides any trade, the evidence that its score predicts returns (independent periods, not overlapping ones), and what blocks it from going live |
| The analyst team (research) | A research director | Whether research makes testable views (horizon, expected outcome, what proves it wrong, a calculation), coverage of held and candidate stocks, and measured signal quality |
| Returns and risk | A risk manager | Each book against SPY since the start, what caused the gap, and whether this week's changes address the cause. Separate "stops losses" from "creates edge" |
| Running the system | An engineering manager | Delivery rate, run reliability, cost and speed per run, work in progress, and where coordination eats the time |

Rules:
- Two to four sentences per lens. Lead with the verdict.
- Name what things are in everyday words. Never "fixes", "the train", "G7" or a PR number
  without saying what it does. A reader who has not seen the threads must understand each line.
- Use real numbers with their unit and their base ("135 of 150 test companies", "about a tenth
  of the 1,500 we score"). Percentages and symbols only. Never dollar holdings or account data.
- Be honest about the gap between activity and progress. Many landed changes can still mean the
  goal did not move.
- Say "no evidence yet" when there is none. Do not round a single period of data up to a trend.

## 3. Report

Follow the `simple-english` reply rules. Use this shape and nothing more:

1. **Short version.** One or two sentences: are we moving toward the goal, and what is the
   biggest gap.
2. One short paragraph per lens, in the order of the table above, each starting with the lens
   name and the professional ("**Data, seen by a data engineer.**").
3. **Bottom line.** One or two sentences, and the one number to watch.
4. **Next steps**, at most three, each with who acts and its size. Include a focus
   recommendation when the work in progress is spread too thin for the goal.

Keep the whole report under about 30 lines.
