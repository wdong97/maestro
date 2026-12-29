---
name: ensemble-review
description: Peer-review the current git diff with a different model family (Claude, Codex, or both via `ensemble review`). Use before committing or pushing for an independent review.
---

# ensemble-review — cross-agent diff review

Drive the `ensemble` CLI (`ensemble` is on PATH). Pick a reviewer from a different model
family than the current session (e.g., `--by claude` from Codex/Gemini, `--by codex` from
Claude/Gemini, or `--by both`).

1. Run: `ensemble review --by <claude|codex|both> [--base REF | --commit SHA | --uncommitted]`
   - no selector = uncommitted vs HEAD
   - `--base origin/main` = review the outgoing branch diff
   Reviewing with a peer needs network — escalate if the sandbox blocks it.
2. Summarize findings ranked by severity with file:line refs, separating
   confirmed bugs from suggestions.
3. Verify any non-trivial finding against the actual code before acting. Offer to
   fix the confirmed issues.

Note: the pre-push hook already runs this automatically on every push (default
reviewer codex; set `ENSEMBLE_REVIEWER=claude` to flip it).
