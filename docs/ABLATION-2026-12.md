# 2026 Harness Ablation Report (Claude · Codex · Gemini)

Date: 2026-12-29

## Evidence Window
- **Claude Code**: all-time counters from `~/.claude.json` (`skillUsage`, `pluginUsage`) +
  full slash-command history `~/.claude/history.jsonl` (2026-01-24..2026-12-20) +
  608 recent session transcripts (2026-11-04..2026-12-29).
- **Codex**: full history `~/.codex/history.jsonl` (2026-03-17..2026-12-28) +
  8,550 session logs (2026-10-16..2026-12-29; 8,316 headless `codex exec`, 234 interactive).
- **Gemini / Antigravity**: 247 transcripts under `~/.gemini/antigravity-cli/brain/`
  (2026-12-06..2026-12-29) + `~/.gemini/config/`.
- **RTK**: `rtk gain` global analytics (316,082 commands, 1,721.7M tokens saved, 75.2%).

## Baseline Always-Loaded Context Tax
- **123 model-invocable skills**: 48,504 chars (~12,126 tokens) across agents
  (Claude: 45,205 chars / ~11.3k tokens; Codex: 15,809 chars / ~4.0k tokens;
  `~/.agents` / Gemini: 9,471 chars / ~2.4k tokens).
- **Shared guidelines + policies**:
  - `maestro/guidelines/coding-guidelines.md`: 152 lines (~6.5 KB)
  - `~/.claude/wsl-dev-serve.md`: 2.5 KB always-loaded in Claude
  - `~/.codex/policies/DURABLE_LEARNING.md`: 103 lines (~5.3 KB) always-loaded in Codex
  - `~/.gemini/config/`: 0 global guidelines wired, 0-byte `mcp_config.json`

## 1. Maestro Skills Ablation (22 → 12 skills)

### Removed / Moved Out (10)
| Skill | Evidence | Reason |
|---|---|---|
| `duel` | Claude 1x (Jun 28), Codex 0, Gemini 0 | Thin wrapper; CLI `ensemble duel` remains in `bin/ensemble` |
| `spawn` | Claude 1x (Jun 17), Codex 1 exec (Nov 2), Gemini 0 | Superseded by Orca/`cb` tabs & native subagents; CLI preserved |
| `ensemble` | Claude 4x (last Aug 7), Codex 0, Gemini 0 | Umbrella doc redundant with `delegate` + `ensemble-review`; CLI moved to `bin/ensemble` |
| `ensemble-doctor` | Claude 1x (Jun 15), Codex 0, Gemini 0 | One-line wrapper for `ensemble doctor` CLI |
| `relay` | Claude 0, Codex 4 exec smoke tests, Gemini 1 | Superseded by `cb send`/`cb queue` orchestration |
| `standup` | Claude 4x (last Sep 24), Codex 13 reads (Nov 5) | Superseded by `cb who` + `metastatus` + `orchestrate` |
| `goal-loop` | Claude 0, Codex 1 read (Nov 3), Gemini 1 | Superseded by native `/goal` (Gemini) and `features.goals` (Codex) |
| `next-steps` | Claude 2x (Aug 8), Codex 311 exec / 18 int | Duplicate: already inlined in `coding-guidelines.md` |
| `start-task` | Claude 1x (Oct 13), Codex 192 exec / 93 int | Duplicate: already inlined in `coding-guidelines.md` |
| `pro-eval` | Claude 3x (Oct 31), Codex 6 exec, Gemini 2 | Hardcoded to CurrentBase Finance; move to `cb-finance/.agents/skills/pro-eval` |

### Retained & Sharpened (12)
`agent-sync`, `board`, `closeout` (89x Claude), `copywriting` (41x Claude), `delegate`
(63x Claude / 63x Codex), `eli5` (57x Claude), `ensemble-review` (active pre-push gate),
`metastatus` (41x Claude), `orchestrate` (fixed missing Codex/Gemini links), `plain-docs`
(142x Codex), `recap` (25x Claude), `skill-audit` (updated for Gemini + MCPs).

All 12 descriptions were tightened, cutting always-loaded maestro skill metadata from
**9,021 → 2,433 chars (-73.0%)**.

## 2. Local & Third-Party Skills (handled by `scripts/ablate-local-harness.sh`)
- **Archive (15 unused / dead-project / superseded skills)** into `~/skill-archive/<date>/`
  with `MANIFEST` + `restore.sh`:
  - `~/.agents/skills/`: `setup-matt-pocock-skills`, `decision-mapping`, `grilling`
    (native `/grill-me`), `domain-modeling`.
  - `~/.claude/skills/`: `codex`, `focus-group`, `codebase-atlas`, `explain`, `catch-up`.
  - `~/.codex/skills/`: `currentbase-phase-closeout`, `currentbase-vault-ops`, `langfuse`,
    `obsidian-project-context`, `obsidian-vault-locations`, `personalized-os-refinement`.
- **Fold into `coding-guidelines.md` & archive (2 tiny single-rule skills)**:
  - `python-venv-discipline` (995 Codex reads for a 1-line venv/`uv` rule)
  - `git-ssh-remote` (63 Codex reads for a 1-line SSH remote rule)
- **Scope to project repos instead of global (6 project-specific skills)**:
  - `cb-finance/.agents/skills/`: `pro-eval`, `analyst-report-card`,
    `currentbase-dogfood-eval`, `currentbase-execute`, `currentbase-visual-artifact`
  - `willmusic_website/.agents/skills/`: `willmusic-git-push`
- **Keep active third-party & local skills**: `codebase-design`, `diagnosing-bugs`,
  `handoff`, `implement`, `prototype`, `resolving-merge-conflicts`, `review`, `tdd`,
  and `ponytail` / `ponytail-audit` / `ponytail-review`.

## 3. MCPs & Plugins Ablation
- **Claude**: remove `vercel` MCP (0 calls), remove `robinhood-trading` MCP (0 calls),
  disable `vercel@claude-plugins-official` (0 skill calls; removes 36 skills + 4
  `SessionStart` hooks). Keep `frontend-design` and `ponytail`.
- **Codex**: keep `robinhood-trading` MCP (required by `cb-finance/scripts/rh-premarket.sh`),
  disable `vibe-security-audit@personal` (last used 2026-06-03).
- **Gemini**: initialize `~/.gemini/config/mcp_config.json` as valid `{ "mcpServers": {} }`.

## 4. `AGENTS.md` / `CLAUDE.md` / `GEMINI.md` & Guidelines Ablation
- **`guidelines/coding-guidelines.md`**: cut from 152 → 73 lines (**6,036 → 3,687 chars, -38.9%**)
  while consolidating rules from Codex's 5,260-char `DURABLE_LEARNING.md` and two single-rule skills.
  - Replaced rigid 36-line `§0` literal intake template with concise non-trivial gate.
  - Compressed early-2026 LLM basics (`§1–§4`) into crisp constraints.
  - Preserved `Land Every Update` and all 8 standing rules (including the 4 newer
    rules: two strikes, replacement tracking, never edit tests to pass, simplify before review).
  - Promoted the 3 generalizable Codex `DURABLE_LEARNING.md` rules (`P-004`, `P-008`,
    `P-009`) and the 2 single-rule skills (`python-venv-discipline`, `git-ssh-remote`).
- **Claude `~/.claude/CLAUDE.md`**: replace always-on `@wsl-dev-serve.md` (2.5 KB) with a
  1-line pointer; slim `RTK.md` to meta-commands (hook already rewrites transparently).
- **Codex `~/.codex/AGENTS.md`**: drop `@DURABLE_LEARNING.md` (103 lines) after
  promoting `P-004`/`P-008`/`P-009` into shared `coding-guidelines.md` (preserving full
  history in `DURABLE_LEARNING_HISTORY.md`); keep concise `RTK.md`.
- **Gemini `~/.gemini/config/AGENTS.md`**: newly wired by `install.sh` to load shared
  `coding-guidelines.md` plus conditional `cb-finance` memory and AWS access pointers.
- **Per-repo `hooks/sync-agent-context.sh`**: versioned in maestro and extended to keep
  `CLAUDE.md`, `AGENTS.md`, and `GEMINI.md` synchronized.

## 5. Upgrade Note (Moving `ensemble` CLI to `bin/ensemble`)
Because `skills/ensemble/scripts/ensemble.sh` moved to `bin/ensemble`, run `./install.sh`
immediately after pulling/merging this branch so `~/.local/bin/ensemble` repoints before
your next `git push` (the global `pre-push` hook invokes `ensemble`).
