# Setting up maestro

Set up maestro on a new machine — Claude Code, Codex, and Gemini (Antigravity) sharing
skills, guidelines, peer review, and one dashboard. About 10 minutes.

**Platform.**

| Your OS | What works |
|---|---|
| Linux, WSL2 | everything — maestro is developed against these |
| macOS | everything except `ps`, `reap`, `stop`, and the RAM/CPU panes in `dash`/`web`. Those read Linux `/proc`; on macOS they print a message saying so instead of reporting nothing. |

`ensemble doctor` reports which side you're on.

The README quickstart is the two-command version. This guide explains each step,
so you know what's happening and can fix it when one fails.

---

## 1. Prerequisites

You need five things on your `PATH`. Check what's missing:

```bash
for c in claude codex tmux python3 git; do printf '%-8s ' "$c"; command -v "$c" || echo MISSING; done
echo "PATH has ~/.local/bin: $(case ":$PATH:" in *":$HOME/.local/bin:"*) echo yes;; *) echo NO;; esac)"
```

| Tool | What it's for | If missing |
|---|---|---|
| `claude` | Claude Code CLI | [install Claude Code](https://claude.com/claude-code) |
| `codex` | OpenAI Codex CLI | `npm i -g @openai/codex` (or your installer) |
| `tmux` | live side-by-side agent panes | `apt install tmux` / `brew install tmux` |
| `python3` | the dashboard TUI + build board (stdlib only) | usually preinstalled |
| `git` | everything | your package manager |

If `~/.local/bin` isn't on your `PATH`, add it to your shell rc and reopen the shell:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc   # or ~/.zshrc
```

Sign in once to each CLI: run `claude` and complete its login prompt, then do the
same for `codex`. Prerequisites are done when both start without asking you to
authenticate.

---

## 2. Install

```bash
git clone https://github.com/wdong97/maestro.git ~/maestro
cd ~/maestro
./install.sh
```

`install.sh` is idempotent and backs up anything it would overwrite to
`<file>.maestro-bak`. It wires up:

- **Skills** → symlinked into `~/.claude/skills/`, `~/.codex/skills/`, and `~/.agents/skills/`
  (which Gemini / Antigravity discovers automatically): `agent-sync`, `board`, `closeout`,
  `copywriting`, `delegate`, `eli5`, `ensemble-review`, `evidence-first`, `metastatus`,
  `orchestrate`, `plain-docs`, `recap`, `skill-audit`.
- **Slash commands** → `~/.claude/commands/` — one per file in `commands/`.
- **CLIs** → `~/.local/bin/`: `ensemble`, `cb`, `board`, `ensemble-tui`, `ensemble-web`.
- **Context sync hook** → `~/.claude/hooks/sync-agent-context.sh` (keeps per-repo
  `CLAUDE.md`, `AGENTS.md`, and `GEMINI.md` symlinked).
- **Coding guidelines** → `@import`ed into `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`,
  and `~/.gemini/config/AGENTS.md`.
- **Pre-push review hook** → global `core.hooksPath` so every repo gets it.

⚠️ That last step is the only one that changes something outside your home-dir dotfiles.
`core.hooksPath` is a **machine-global** git setting that takes precedence over every
repo's own `.git/hooks` (maestro's hook chains to a repo-local `pre-push` if one exists,
so nothing is silently disabled). install.sh records the previous value and tells you
what it was. To skip it entirely:

```bash
./install.sh --no-hook     # everything else; no git config touched
```

You can add the review gate later, per-repo (`ensemble install-review-hook`) or globally
(`ensemble install-review-hook --global`). `./uninstall.sh` restores whatever
`core.hooksPath` was before — including unsetting it if it was unset.

Because everything is a symlink into the repo, editing a file in `~/maestro`
takes effect immediately, and `git pull` updates the whole system.

---

## 3. Verify

`install.sh` runs `ensemble doctor` for you and prints the result. Expect `0 fail`.
It checks the CLIs, the skill/command/symlink wiring, the push hook, the artifacts
dir, and network reachability to both model APIs.

```bash
ensemble doctor      # run it again any time something feels off
```

It's the fastest way to localize a problem.

One expected note: a `WARN` for "no tmux server running yet" is normal before your
first run.

---

## 4. When changes take effect

| You change… | Takes effect… |
|---|---|
| a CLI script (`ensemble`, `board`) or the push hook | immediately |
| a skill, slash command, or the coding guidelines | **next agent session** |
| add a *new* skill / command / bin file | re-run `./install.sh`, then next session |

So after installing, **start a fresh Claude or Codex session** to pick up the skills
and commands. (An already-open session won't see them.)

---

## 5. Your first runs

### Duel — both models, one answer
```bash
ensemble duel "What's the cleanest fix for <a real problem>?"
tmux attach -t duel-<name>     # watch both panes; Ctrl-b d to detach
```
When both finish, the orchestrating agent reads `~/.ensemble/duel/<name>/{claude,codex}.out`
and synthesizes. From inside Claude use `/duel`; from Codex use `$duel`.

### Delegate — hand work to another model
Keep planning and taste in your session; dispatch the build to any implementer:
```bash
ensemble delegate --to codex --eff high "Implement <spec>; keep tests green."
ensemble delegate --to opus "Polish the dashboard layout; match existing styles."
```
`--to` takes `opus | fable | sonnet | haiku | codex` or a full model id, and auto-routes
to the right CLI. Friendly names aren't version-pinned — each CLI resolves them to its
own current latest (`codex` uses the model in your `~/.codex/config.toml`), so `--to opus`
always means today's Opus. Effort scales to the task (Codex), so trivial work doesn't pay
for `xhigh`. It runs in the background and shows in `ensemble jobs`.

### Review on every push
Just push. The hook has the other agent review your diff and asks before it leaves:
```bash
git push                      # → peer review → "push anyway? [y/N]"
ENSEMBLE_REVIEW=0 git push    # skip it once
```

### Watch what's running
```bash
ensemble jobs                 # every run + status, from any terminal
ensemble tail last            # follow the most recent run live
ensemble dash                 # interactive dashboard — run in a REAL terminal (not an agent box)
```

### Track the work on a board
```bash
cd <your-project>
board init                    # scaffold orchestration/ (edit board-state.json: project + slices)
board serve                   # open the live Kanban + roadmap
board claim S1.api --owner you  →  board progress …  →  board review …  →  board done …
```

---

## 6. How agents use this (for Claude & Codex)

Agents don't need to be told the commands — the skills are auto-available and
description-triggered. As an agent working in any repo on this machine:

- The **coding guidelines** are already in your context (via the `@import`).
- To run a head-to-head, use the **`duel`** skill / `ensemble duel`. To delegate, use
  the matching **`delegate-*`** skill. To review a diff, **`ensemble review`**.
- To coordinate multi-agent work, use the **`board`** skill: `board claim` before you
  start, `board progress`/`block` as you go, `board review`→`done` with `board gate`
  evidence, and `board add ITER "…"` for unplanned work. Claim before starting so two
  agents don't collide.
- Treat the other agent's output as a suggestion until you verify it against the repo
  and tests. Read `*.out` (clean answers), not the full `*.log` streams.

Run `ensemble doctor` to confirm you can reach both APIs (a network FAIL from inside a
sandboxed Codex run means you need to escalate that run's permissions).

---

## 7. More machines

Same two commands per machine — the repo carries the whole system, and the installer
verifies itself:

```bash
git clone https://github.com/wdong97/maestro.git ~/maestro
cd ~/maestro && ./install.sh
```

Pull updates anytime with `git pull`. Symlinks mean edits to existing skills are live
immediately — but **re-run `./install.sh` after any pull that adds or removes a skill or
command**. Adding one needs a new link; removing one leaves a dangling link behind until
install prunes it (and restores whatever it had displaced).

---

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| `ensemble: command not found` | `~/.local/bin` not on `PATH` — see step 1, reopen shell |
| Slash command / skill not showing | start a **new** agent session; for a brand-new one, re-run `./install.sh` |
| `ensemble dash` errors with `cbreak()` / curses | you're in an agent's command box or a pipe — run it in a real terminal, or use `ensemble jobs` |
| A delegation "hangs" forever | it's usually just `xhigh` being slow — `ensemble tail <name>` to confirm it's moving; lower `--eff` |
| Codex run can't reach the API | its sandbox blocked network — re-run with escalated permissions |
| dashboard / board page won't load | it must be *served*, not opened as a file — use `board serve` / the board's `serve.sh` |
| push isn't reviewed | confirm the hook: `git config --global core.hooksPath` should point at `~/.config/git/hooks` |

Still stuck? `ensemble doctor` first — it names the broken piece.
