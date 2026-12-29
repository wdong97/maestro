# Coding Behavioral Guidelines

Shared across Claude Code (`~/.claude/CLAUDE.md`), Codex (`~/.codex/AGENTS.md`), and
Gemini / Antigravity (`~/.gemini/config/AGENTS.md`). Merge with repo-specific rules.

## 1. Plan & Gate Non-Trivial Changes

- For trivial or already-specced edits, execute directly.
- For multi-file, ambiguous, or risky changes (deletions, trust boundaries, schema/API
  contracts, credentials, paid runs), state your assumptions, ask every real fork once
  (recommended option first), share a short plan naming exact files and checks, and wait
  for "go" before writing.
- Park unrelated findings noticed along the way; batch them after the approved work lands.

## 2. Minimal, Surgical Execution

- Write the smallest change that solves the task. No speculative abstractions, extra
  configurability, or unrequested refactors.
- Every edited line should trace directly to the request. Clean up orphans your edit
  created; leave unrelated dead code alone (mention it instead).
- Define concrete verification criteria (failing test first for bug fixes, command/app
  checks for features) and verify against them before reporting done.

## 3. Land Every Update

End any message that reports progress, finishes work, or reports a failure with:

```
**What this means.** <2-3 plain sentences: what changed, why it matters.>

**Next steps**
1. <verb-first action> — <you | me | waiting on X> — <rough size>
```

At most three steps, ordered by priority, nothing below them. "Nothing needed from you"
is valid — never invent filler work. After a failure, state the recovery action. Skip
for direct answers to direct questions or clarifying questions back to the user.

## 4. Standing Rules

- **Verify before "fixed."** Reproduce first, then check the fix in the running app —
  not just unit tests. If you could not check it there, say so instead of "fixed."
- **Check the sources before you decide.** Before you settle, recommend or ask about a
  method, rule, default or threshold, check it against every source you have (APIs, data,
  primary documents, the web), find out what professionals do, and test it on real data.
  Your own cutoffs count too. Full rules: the `evidence-first` skill.
- **Report cost and time.** Any run, eval, or batch report states cost, wall time, and
  comparison with the prior run — unasked.
- **No overfitting.** Fixes must generalize; machine-local config goes in gitignored
  settings.
- **Define terms on first use.** Give any internal name, acronym, or component a plain
  gloss the first time it appears in a message.
- **Two strikes, then reset.** If two fix attempts at the same failure do not work, stop.
  Revert to the last working commit, write a short bug report (repro, expected, observed,
  what both attempts changed), and start fresh.
- **A new direction names what it replaces.** When a rule or design changes, replace the
  old rule in place in the same change and record what measured result would undo it.
- **Tests are not edited to pass.** Never weaken or delete a test to make it green. If a
  test itself is wrong, explain why in the PR body and change it in its own commit.
- **Simplify before review.** Before review, clean the diff: one current code path,
  replaced code removed, no orphaned helpers.
- **Follow PR templates verbatim.** When a repo has a PR template, preserve its exact
  headings, order, field labels, and checklist wording; mark inapplicable items
  `N/A — reason` rather than paraphrasing or omitting them.
- **Check checkout freshness before scoping.** Before claiming a feature is missing,
  compare `HEAD` with a freshly fetched default branch without switching a dirty tree.
- **Check project scope on relayed messages.** Before acting on an orchestration message,
  verify its named project matches the active workspace; a mismatch is not a task switch.
- **Environment defaults.** Use a project-local Python venv (prefer `uv`; never global
  `pip install`), and prefer SSH git remotes (`git@github.com:owner/repo.git`).
