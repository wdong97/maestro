#!/usr/bin/env bash
# ablate-local-harness.sh — Apply the 2026 harness ablation to machine-local configs
# across Claude Code (~/.claude), Codex (~/.codex), Gemini (~/.gemini/config), and
# shared ~/.agents/skills.
#
# DRY-RUN BY DEFAULT. Pass --apply to execute.
# In --apply mode, writes backups, ~/skill-archive/<date>/MANIFEST, and an executable
# ~/skill-archive/<date>/restore.sh so one command undoes the entire batch.
set -euo pipefail

APPLY=0
for a in "$@"; do
  case "$a" in
    --apply) APPLY=1 ;;
    -h|--help)
      cat <<'HELP'
Usage: ./scripts/ablate-local-harness.sh [--apply]

  (no flags)   Dry-run: print every local skill archive, repo move, MCP/plugin edit,
               and CLAUDE.md/AGENTS.md/GEMINI update without modifying anything.
  --apply      Back up originals to ~/skill-archive/<YYYY-MM-DD>/, apply changes,
               and write MANIFEST + restore.sh for one-command rollback.
HELP
      exit 0 ;;
    *) echo "unknown flag: $a (try --help)" >&2; exit 2 ;;
  esac
done

exec python3 - "$APPLY" <<'PY'
import datetime
import json
import os
import pathlib
import re
import shlex
import shutil
import stat
import sys

APPLY = sys.argv[1] == "1"
HOME = pathlib.Path.home()
TODAY = datetime.date.today().isoformat()
ARCHIVE_DIR = HOME / "skill-archive" / TODAY
BACKUP_DIR = ARCHIVE_DIR / "config-backups"

SKILL_ROOTS = [
    HOME / ".claude/skills",
    HOME / ".codex/skills",
    HOME / ".agents/skills",
    HOME / ".gemini/config/skills",
]

# 1. Unused / superseded / folded-into-guidelines skills to archive
ARCHIVE_SKILLS = [
    # Third-party ~/.agents/skills (unused or superseded by native /grill-me)
    (HOME / ".agents/skills/setup-matt-pocock-skills", "0 uses; one-time setup helper"),
    (HOME / ".agents/skills/decision-mapping", "0 uses across full log window"),
    (HOME / ".agents/skills/grilling", "0 recent uses (last 2026-06-24); native /grill-me & intake cover this"),
    (HOME / ".agents/skills/domain-modeling", "minimal use (1-2x); generic guidance"),
    # Unversioned ~/.claude/skills (unused or superseded)
    (HOME / ".claude/skills/codex", "superseded by maestro delegate + ensemble-review"),
    (HOME / ".claude/skills/focus-group", "0 recent uses (last 2026-07-08)"),
    (HOME / ".claude/skills/codebase-atlas", "1 use ever (2026-08-27)"),
    (HOME / ".claude/skills/explain", "0 uses ever; overlaps eli5"),
    (HOME / ".claude/skills/catch-up", "0 recent uses (last 2026-10-27); overlaps recap"),
    # Unversioned ~/.codex/skills (unused, dead projects, or folded into coding-guidelines.md)
    (HOME / ".codex/skills/currentbase-phase-closeout", "0 uses; old currentbase-v2 repo"),
    (HOME / ".codex/skills/currentbase-vault-ops", "0 recent uses (last 2026-08-25)"),
    (HOME / ".codex/skills/langfuse", "0 uses ever"),
    (HOME / ".codex/skills/obsidian-project-context", "0 uses ever"),
    (HOME / ".codex/skills/obsidian-vault-locations", "0 recent uses (last 2026-10-19)"),
    (HOME / ".codex/skills/personalized-os-refinement", "1 use ever (2026-06-11)"),
    (HOME / ".codex/skills/python-venv-discipline", "folded into shared coding-guidelines.md (avoids 995 SKILL.md reads)"),
    (HOME / ".codex/skills/git-ssh-remote", "folded into shared coding-guidelines.md (avoids 63 SKILL.md reads)"),
]

# 2. Project-specific skills to move from global homes into their project's .agents/skills/
PROJECT_MOVES = [
    (HOME / ".claude/skills/analyst-report-card", HOME / "devel/cb-finance/.agents/skills/analyst-report-card", "cb-finance only"),
    (HOME / ".codex/skills/currentbase-dogfood-eval", HOME / "devel/cb-finance/.agents/skills/currentbase-dogfood-eval", "cb-finance only"),
    (HOME / ".codex/skills/currentbase-execute", HOME / "devel/cb-finance/.agents/skills/currentbase-execute", "cb-finance only"),
    (HOME / ".codex/skills/currentbase-visual-artifact", HOME / "devel/cb-finance/.agents/skills/currentbase-visual-artifact", "cb-finance only"),
    (HOME / ".codex/skills/willmusic-git-push", HOME / "devel/willmusic_website/.agents/skills/willmusic-git-push", "willmusic_website only"),
]

manifest_lines = []
restore_cmds = [
    "#!/usr/bin/env bash",
    "# Auto-generated rollback script for ablate-local-harness.sh",
    "set -euo pipefail",
]


def log(tag: str, msg: str):
    prefix = "APPLY" if APPLY else "DRY-RUN"
    print(f"[{prefix}] {tag:10s} {msg}")


def find_symlinks_pointing_to(real_target: pathlib.Path):
    resolved = real_target.resolve()
    links = []
    for root in SKILL_ROOTS:
        if not root.is_dir():
            continue
        for entry in sorted(root.iterdir()):
            if entry.is_symlink():
                try:
                    if entry.resolve() == resolved:
                        links.append((entry, os.readlink(entry)))
                except OSError:
                    pass
    return links


def backup_file(src: pathlib.Path):
    if not src.exists():
        return
    rel = str(src).lstrip("/").replace("/", "__")
    dst = BACKUP_DIR / rel
    if APPLY:
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        if not dst.exists():
            shutil.copy2(src, dst)
        restore_cmds.append(f"cp -p {shlex.quote(str(dst))} {shlex.quote(str(src))}")


print(f"=== ablate-local-harness ({'APPLY' if APPLY else 'DRY-RUN'}) ===")

# ---- Step 1: Archive unused / folded skills ----
for src, reason in ARCHIVE_SKILLS:
    if not src.exists() or src.is_symlink():
        continue
    name = src.name
    dst = ARCHIVE_DIR / name
    links = find_symlinks_pointing_to(src)
    link_desc = ", ".join(f"{p} -> {t}" for p, t in links) or "(none)"
    log("ARCHIVE", f"{src} -> {dst}  ({reason}; links: {link_desc})")
    if APPLY:
        ARCHIVE_DIR.mkdir(parents=True, exist_ok=True)
        if dst.exists():
            dst = ARCHIVE_DIR / f"{name}-{src.parent.parent.name}"
        shutil.move(str(src), str(dst))
        restore_cmds.append(f"mkdir -p {shlex.quote(str(src.parent))} && mv {shlex.quote(str(dst))} {shlex.quote(str(src))}")
        for lp, raw_target in links:
            lp.unlink(missing_ok=True)
            restore_cmds.append(f"ln -sfn {shlex.quote(raw_target)} {shlex.quote(str(lp))}")
        manifest_lines.append(f"{name}\t{src}\t{link_desc}\t{reason}")

# ---- Step 2: Scope project-specific skills into their repos ----
for src, dst, reason in PROJECT_MOVES:
    if not src.exists() or src.is_symlink():
        continue
    repo_root = dst.parent.parent.parent
    if not repo_root.is_dir():
        log("SKIP", f"{src} -> {dst} (repo {repo_root} not found on disk)")
        continue
    if dst.exists():
        log("SKIP", f"{dst} already exists; remove global copy {src} manually if desired")
        continue
    links = find_symlinks_pointing_to(src)
    log("SCOPE", f"{src} -> {dst}  ({reason}; removing {len(links)} global symlink(s))")
    if APPLY:
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(src), str(dst))
        restore_cmds.append(f"mv {shlex.quote(str(dst))} {shlex.quote(str(src))}")
        for lp, raw_target in links:
            lp.unlink(missing_ok=True)
            restore_cmds.append(f"ln -sfn {shlex.quote(raw_target)} {shlex.quote(str(lp))}")
        manifest_lines.append(f"{src.name}\t{src}\tmoved to {dst}\t{reason}")

# ---- Step 3: Claude MCPs (~/.claude.json) ----
claude_json = HOME / ".claude.json"
if claude_json.exists():
    data = json.loads(claude_json.read_text())
    mcps = data.get("mcpServers") or {}
    to_drop = [k for k in ("vercel", "robinhood-trading") if k in mcps]
    if to_drop:
        log("CLAUDE-MCP", f"{claude_json}: remove unused mcpServers {to_drop}")
        if APPLY:
            backup_file(claude_json)
            for k in to_drop:
                mcps.pop(k, None)
            claude_json.write_text(json.dumps(data, indent=2) + "\n")

# ---- Step 4: Claude plugins (~/.claude/settings.json) ----
claude_settings = HOME / ".claude/settings.json"
if claude_settings.exists():
    sdata = json.loads(claude_settings.read_text())
    ep = sdata.get("enabledPlugins") or {}
    if ep.get("vercel@claude-plugins-official") is True:
        log("CLAUDE-PLG", f"{claude_settings}: disable vercel@claude-plugins-official (36 unused skills + 4 SessionStart hooks)")
        if APPLY:
            backup_file(claude_settings)
            ep["vercel@claude-plugins-official"] = False
            claude_settings.write_text(json.dumps(sdata, indent=2) + "\n")

# ---- Step 5: Codex plugins (~/.codex/config.toml) ----
codex_toml = HOME / ".codex/config.toml"
if codex_toml.exists():
    txt = codex_toml.read_text()
    pat = r'(\[plugins\."vibe-security-audit@personal"\]\s*\n\s*enabled\s*=\s*)true'
    if re.search(pat, txt):
        log("CODEX-PLG", f"{codex_toml}: disable vibe-security-audit@personal (unused since 2026-06-03); keep robinhood-trading MCP")
        if APPLY:
            backup_file(codex_toml)
            codex_toml.write_text(re.sub(pat, r"\1false", txt))

# ---- Step 6: Claude CLAUDE.md + slim RTK.md ----
claude_md = HOME / ".claude/CLAUDE.md"
if claude_md.exists():
    txt = claude_md.read_text()
    if "@wsl-dev-serve.md" in txt:
        log("CLAUDE-MD", f"{claude_md}: replace always-on @wsl-dev-serve.md (2.5 KB) with 1-line conditional pointer")
        if APPLY:
            backup_file(claude_md)
            new_txt = txt.replace(
                "@wsl-dev-serve.md",
                "WSL2 local preview servers: bind `0.0.0.0`, share `http://localhost:<port>`; if Windows loopback fails, read `~/.claude/wsl-dev-serve.md`.",
            )
            claude_md.write_text(new_txt)

claude_rtk = HOME / ".claude/RTK.md"
if claude_rtk.exists() and len(claude_rtk.read_text()) > 350:
    log("CLAUDE-RTK", f"{claude_rtk}: slim to concise meta-commands (PreToolUse hook already rewrites Bash commands)")
    if APPLY:
        backup_file(claude_rtk)
        claude_rtk.write_text(
            "# RTK\n\n"
            "Shell commands are transparently rewritten by the Claude `PreToolUse` hook.\n"
            "Meta commands: `rtk gain`, `rtk gain --history`, `rtk proxy <cmd>` (raw unfiltered output).\n"
        )

# ---- Step 7: Codex AGENTS.md (drop @DURABLE_LEARNING.md after promoting P-004/P-008/P-009) ----
codex_md = HOME / ".codex/AGENTS.md"
if codex_md.exists():
    txt = codex_md.read_text()
    dl_line = "@/home/wdong/.codex/policies/DURABLE_LEARNING.md\n"
    if dl_line in txt:
        log("CODEX-MD", f"{codex_md}: drop always-on @DURABLE_LEARNING.md (general rules promoted into shared coding-guidelines.md; history kept on disk)")
        if APPLY:
            backup_file(codex_md)
            codex_md.write_text(txt.replace(dl_line, ""))

# ---- Step 8: Gemini ~/.gemini/config/AGENTS.md + mcp_config.json ----
gemini_dir = HOME / ".gemini/config"
gemini_md = gemini_dir / "AGENTS.md"
desired_gemini_lines = [
    "@[coding-guidelines](./coding-guidelines.md)",
    "",
    "Shared private memory for cb-finance (only when working in cb-finance): read ~/devel/agent-memory/cb-finance/MEMORY.md and the files it links.",
    "",
    "AWS access on this WSL machine: read /home/wdong/.config/aws/AGENT_ACCESS.md before AWS operations. The CLI, named dev profile, and SSO cache are shared across sessions under this user.",
]
cur_gemini = gemini_md.read_text() if gemini_md.exists() else ""
missing_g = [l for l in desired_gemini_lines if l and l not in cur_gemini]
if missing_g:
    log("GEMINI-MD", f"{gemini_md}: add {len(missing_g)} shared instruction line(s) for parity with Claude & Codex")
    if APPLY:
        gemini_dir.mkdir(parents=True, exist_ok=True)
        if gemini_md.exists():
            backup_file(gemini_md)
        sep = "\n" if cur_gemini and not cur_gemini.endswith("\n") else ""
        gemini_md.write_text(cur_gemini + sep + "\n".join(desired_gemini_lines) + "\n")

gemini_mcp = gemini_dir / "mcp_config.json"
if gemini_mcp.exists() and gemini_mcp.stat().st_size == 0:
    log("GEMINI-MCP", f"{gemini_mcp}: initialize 0-byte file with valid JSON {{\"mcpServers\": {{}}}}")
    if APPLY:
        backup_file(gemini_mcp)
        gemini_mcp.write_text('{\n  "mcpServers": {}\n}\n')

# ---- Write MANIFEST & restore.sh ----
if APPLY:
    ARCHIVE_DIR.mkdir(parents=True, exist_ok=True)
    if manifest_lines:
        with (ARCHIVE_DIR / "MANIFEST").open("a") as f:
            for line in manifest_lines:
                f.write(line + "\n")
    restore_path = ARCHIVE_DIR / "restore.sh"
    restore_path.write_text("\n".join(restore_cmds) + "\n")
    restore_path.chmod(restore_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    print(f"\nApplied. Rollback script written to: {restore_path}")
    print("Next: run ./install.sh to prune removed maestro skill symlinks and link Gemini guidelines.")
else:
    print("\nDry-run complete — no files were modified. Re-run with --apply after reviewing.")
PY
