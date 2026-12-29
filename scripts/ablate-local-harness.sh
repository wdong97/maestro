#!/usr/bin/env bash
# ablate-local-harness.sh — Apply the 2026 harness ablation to machine-local configs
# across Claude Code (~/.claude), Codex (~/.codex), Gemini (~/.gemini/config), and
# shared ~/.agents/skills.
#
# DRY-RUN BY DEFAULT. Pass --apply to execute (close running claude/codex sessions first,
# or pass --allow-running to bypass the live-client safety guard).
# In --apply mode, creates an owner-only timestamped archive under
# ~/skill-archive/<YYYY-MM-DD-HHMMSS>/ with config backups, MANIFEST, and an
# executable restore.sh that checks hashes before overwriting modified configs.
set -euo pipefail

APPLY=0
ALLOW_RUNNING=0
for a in "$@"; do
  case "$a" in
    --apply) APPLY=1 ;;
    --allow-running) ALLOW_RUNNING=1 ;;
    -h|--help)
      cat <<'HELP'
Usage: ./scripts/ablate-local-harness.sh [--apply] [--allow-running]

  (no flags)       Dry-run: print every local skill archive, repo move, MCP/plugin edit,
                   and CLAUDE.md/AGENTS.md/GEMINI update without modifying anything.
  --apply          Back up originals to an owner-only ~/skill-archive/<timestamp>/ dir,
                   apply changes atomically, and write MANIFEST + restore.sh for rollback.
  --allow-running  Allow --apply even if claude or codex processes are currently running.
HELP
      exit 0 ;;
    *) echo "unknown flag: $a (try --help)" >&2; exit 2 ;;
  esac
done

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

exec python3 - "$APPLY" "$ALLOW_RUNNING" "$REPO" <<'PY'
import datetime
import hashlib
import json
import os
import pathlib
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile

APPLY = sys.argv[1] == "1"
ALLOW_RUNNING = sys.argv[2] == "1"
REPO = pathlib.Path(sys.argv[3])
HOME = pathlib.Path.home()
STAMP = datetime.datetime.now().strftime("%Y-%m-%d-%H%M%S")
ARCHIVE_ROOT = HOME / "skill-archive"
ARCHIVE_DIR = ARCHIVE_ROOT / f"{STAMP}-{os.getpid()}"
BACKUP_DIR = ARCHIVE_DIR / "config-backups"
# Pre-removal maestro revision containing skills/pro-eval/SKILL.md
PRO_EVAL_REV = "e28aee3adbdd8b640dea8b5da0c4ba8ae1a73c48"

# Ensure all new files and archive directories are owner-only (0700/0600)
os.umask(0o077)

SKILL_ROOTS = [
    HOME / ".claude/skills",
    HOME / ".codex/skills",
    HOME / ".agents/skills",
    HOME / ".gemini/config/skills",
]

ARCHIVE_SKILLS = [
    (HOME / ".agents/skills/setup-matt-pocock-skills", "0 uses; one-time setup helper"),
    (HOME / ".agents/skills/decision-mapping", "0 uses across full log window"),
    (HOME / ".agents/skills/grilling", "0 recent uses (last 2026-06-24); native /grill-me & intake cover this"),
    (HOME / ".agents/skills/domain-modeling", "minimal use (1-2x); generic guidance"),
    (HOME / ".claude/skills/codex", "superseded by maestro delegate + ensemble-review"),
    (HOME / ".claude/skills/focus-group", "0 recent uses (last 2026-07-08)"),
    (HOME / ".claude/skills/codebase-atlas", "1 use ever (2026-08-27)"),
    (HOME / ".claude/skills/explain", "0 uses ever; overlaps eli5"),
    (HOME / ".claude/skills/catch-up", "0 recent uses (last 2026-10-27); overlaps recap"),
    (HOME / ".codex/skills/currentbase-phase-closeout", "0 uses; old currentbase-v2 repo"),
    (HOME / ".codex/skills/currentbase-vault-ops", "0 recent uses (last 2026-08-25)"),
    (HOME / ".codex/skills/langfuse", "0 uses ever"),
    (HOME / ".codex/skills/obsidian-project-context", "0 uses ever"),
    (HOME / ".codex/skills/obsidian-vault-locations", "0 recent uses (last 2026-10-19)"),
    (HOME / ".codex/skills/personalized-os-refinement", "1 use ever (2026-06-11)"),
    (HOME / ".codex/skills/python-venv-discipline", "folded into shared coding-guidelines.md (avoids 995 SKILL.md reads)"),
    (HOME / ".codex/skills/git-ssh-remote", "folded into shared coding-guidelines.md (avoids 63 SKILL.md reads)"),
]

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
    "# Pass --force to overwrite config files modified after the migration.",
    "set -euo pipefail",
    'FORCE=0; [ "${1:-}" = "--force" ] && FORCE=1',
    "safe_restore() {",
    '  local bak="$1" dst="$2" expected="$3" cur="" tmp=""',
    '  if [ -L "$dst" ]; then',
    '    echo "SKIP $dst (destination is now a symlink; restore manually from $bak)" >&2',
    "    return 0",
    "  fi",
    '  if [ "$FORCE" != 1 ] && [ -f "$dst" ]; then',
    '    cur="$(python3 -c \'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())\' "$dst")"',
    '    if [ "$cur" != "$expected" ]; then',
    '      echo "SKIP $dst (modified since migration; re-run restore.sh --force or restore manually from $bak)" >&2',
    "      return 0",
    "    fi",
    "  fi",
    '  tmp="$(mktemp "$(dirname "$dst")/.restore.XXXXXX")"',
    '  cp -p "$bak" "$tmp" && mv -f "$tmp" "$dst"',
    "}",
    "safe_remove() {",
    '  local dst="$1" expected="$2" cur=""',
    '  [ -f "$dst" ] && [ ! -L "$dst" ] || return 0',
    '  if [ "$FORCE" != 1 ]; then',
    '    cur="$(python3 -c \'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())\' "$dst")"',
    '    if [ "$cur" != "$expected" ]; then',
    '      echo "SKIP rm $dst (modified since migration; re-run restore.sh --force to remove)" >&2',
    "      return 0",
    "    fi",
    "  fi",
    '  rm -f "$dst"',
    "}",
]
mutated = False


def log(tag: str, msg: str):
    prefix = "APPLY" if APPLY else "DRY-RUN"
    print(f"[{prefix}] {tag:10s} {msg}")


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def running_clients():
    found = []
    for name in ("claude", "codex"):
        r = subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", name], capture_output=True, check=False)
        if r.returncode == 0 and r.stdout.strip():
            found.append(name)
    return found


def ensure_owner_dir(path: pathlib.Path):
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(path, 0o700)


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


def backup_file(src: pathlib.Path) -> pathlib.Path:
    """Copy src to owner-only backup dir and return the backup path."""
    ensure_owner_dir(ARCHIVE_DIR)
    ensure_owner_dir(BACKUP_DIR)
    rel = str(src).lstrip("/").replace("/", "__")
    dst = BACKUP_DIR / rel
    if not dst.exists():
        fd, tmp_name = tempfile.mkstemp(dir=str(BACKUP_DIR), prefix=".bak-")
        try:
            os.chmod(tmp_name, 0o600)
            with os.fdopen(fd, "wb") as out_f, src.open("rb") as in_f:
                shutil.copyfileobj(in_f, out_f)
            os.replace(tmp_name, dst)
        except Exception:
            pathlib.Path(tmp_name).unlink(missing_ok=True)
            raise
    return dst


def atomic_write_text(path: pathlib.Path, content: str, expected_stat=None):
    """Write and fsync temp file, reject symlinks, verify expected_stat before replace."""
    if path.is_symlink():
        raise RuntimeError(f"{path} is a symlink (managed dotfiles?); refusing to replace symlink")
    mode = stat.S_IMODE(expected_stat.st_mode) if expected_stat is not None else 0o600
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=f".{path.name}.")
    try:
        os.chmod(tmp_name, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
            fh.flush()
            os.fsync(fh.fileno())
        if expected_stat is not None:
            if not path.exists() or path.is_symlink():
                raise RuntimeError(f"{path} was removed or replaced concurrently; aborting write safely")
            cur = path.stat()
            if (cur.st_mtime_ns, cur.st_size) != (expected_stat.st_mtime_ns, expected_stat.st_size):
                raise RuntimeError(f"concurrent modification detected on {path}; aborting write safely")
        os.replace(tmp_name, path)
    except Exception:
        pathlib.Path(tmp_name).unlink(missing_ok=True)
        raise


def write_rollback_artifacts():
    if not APPLY or not mutated:
        return
    ensure_owner_dir(ARCHIVE_DIR)
    if manifest_lines:
        with (ARCHIVE_DIR / "MANIFEST").open("a", encoding="utf-8") as f:
            for line in manifest_lines:
                f.write(line + "\n")
    restore_path = ARCHIVE_DIR / "restore.sh"
    restore_path.write_text("\n".join(restore_cmds) + "\n", encoding="utf-8")
    os.chmod(restore_path, 0o700)
    print(f"\nRollback script written to: {restore_path}")


# ---- Guard against live writers when applying ----
if APPLY and not ALLOW_RUNNING:
    live = running_clients()
    if live:
        print(
            f"ERROR: active {', '.join(live)} process(es) detected. Stop running clients before "
            f"--apply so live sessions cannot overwrite ~/.claude.json or ~/.codex/config.toml "
            f"(or re-run with --allow-running).",
            file=sys.stderr,
        )
        sys.exit(1)

# ---- Preflight: reject symlinked config files & parse all configs BEFORE mutating ----
CONFIG_TARGETS = [
    HOME / ".claude.json",
    HOME / ".claude/settings.json",
    HOME / ".claude/CLAUDE.md",
    HOME / ".claude/RTK.md",
    HOME / ".codex/config.toml",
    HOME / ".codex/AGENTS.md",
    HOME / ".gemini/config/AGENTS.md",
    HOME / ".gemini/config/mcp_config.json",
]
symlinked = [p for p in CONFIG_TARGETS if p.is_symlink()]
if symlinked:
    msg = "refusing to replace symlinked config file(s): " + ", ".join(str(p) for p in symlinked)
    if APPLY:
        print(f"ERROR: {msg}", file=sys.stderr)
        sys.exit(1)
    else:
        print(f"[DRY-RUN] BLOCKER    {msg}", file=sys.stderr)

claude_json = HOME / ".claude.json"
claude_json_data, claude_json_stat = None, None
if claude_json.exists() and not claude_json.is_symlink():
    claude_json_stat = claude_json.stat()
    claude_json_data = json.loads(claude_json.read_text(encoding="utf-8"))

claude_settings = HOME / ".claude/settings.json"
claude_settings_data, claude_settings_stat = None, None
if claude_settings.exists() and not claude_settings.is_symlink():
    claude_settings_stat = claude_settings.stat()
    claude_settings_data = json.loads(claude_settings.read_text(encoding="utf-8"))

codex_toml = HOME / ".codex/config.toml"
codex_toml_txt, codex_toml_stat = None, None
if codex_toml.exists() and not codex_toml.is_symlink():
    codex_toml_stat = codex_toml.stat()
    codex_toml_txt = codex_toml.read_text(encoding="utf-8")

print(f"=== ablate-local-harness ({'APPLY' if APPLY else 'DRY-RUN'}) ===")

try:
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
            ensure_owner_dir(ARCHIVE_DIR)
            if dst.exists():
                dst = ARCHIVE_DIR / f"{name}-{src.parent.parent.name}"
            shutil.move(str(src), str(dst))
            mutated = True
            restore_cmds.append(
                f"mkdir -p {shlex.quote(str(src.parent))} && mv {shlex.quote(str(dst))} {shlex.quote(str(src))}"
            )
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
            mutated = True
            restore_cmds.append(f"mv {shlex.quote(str(dst))} {shlex.quote(str(src))}")
            for lp, raw_target in links:
                lp.unlink(missing_ok=True)
                restore_cmds.append(f"ln -sfn {shlex.quote(raw_target)} {shlex.quote(str(lp))}")
            manifest_lines.append(f"{src.name}\t{src}\tmoved to {dst}\t{reason}")

    # ---- Step 2b: Preserve pro-eval inside cb-finance from fixed pre-removal revision ----
    pro_eval_dst = HOME / "devel/cb-finance/.agents/skills/pro-eval/SKILL.md"
    if (HOME / "devel/cb-finance").is_dir() and not pro_eval_dst.exists():
        pro_eval_src = HOME / ".claude/skills/pro-eval/SKILL.md"
        pro_eval_text = None
        if pro_eval_src.exists():
            pro_eval_text = pro_eval_src.read_text(encoding="utf-8")
        else:
            r = subprocess.run(
                ["git", "-C", str(REPO), "show", f"{PRO_EVAL_REV}:skills/pro-eval/SKILL.md"],
                capture_output=True, text=True, check=False,
            )
            if r.returncode == 0 and r.stdout:
                pro_eval_text = r.stdout
        if pro_eval_text:
            log("SCOPE", f"pro-eval -> {pro_eval_dst}  (cb-finance only; preserved from {PRO_EVAL_REV[:7]})")
            if APPLY:
                pro_eval_dst.parent.mkdir(parents=True, exist_ok=True)
                atomic_write_text(pro_eval_dst, pro_eval_text)
                mutated = True
                restore_cmds.append(
                    f"safe_remove {shlex.quote(str(pro_eval_dst))} {sha256_text(pro_eval_text)} && (rmdir {shlex.quote(str(pro_eval_dst.parent))} 2>/dev/null || true)"
                )
                manifest_lines.append(f"pro-eval\tmaestro:{PRO_EVAL_REV[:7]}:skills/pro-eval\tcopied to {pro_eval_dst}\tcb-finance only")
        else:
            log(
                "WARN",
                f"could not locate pro-eval (missing local copy and git rev {PRO_EVAL_REV[:7]} in shallow clone); "
                f"fetch full history if you want to copy pro-eval into {pro_eval_dst}",
            )

    # ---- Step 3: Claude MCPs (~/.claude.json) ----
    if claude_json_data is not None:
        mcps = claude_json_data.get("mcpServers") or {}
        to_drop = [k for k in ("vercel", "robinhood-trading") if k in mcps]
        if to_drop:
            log("CLAUDE-MCP", f"{claude_json}: remove unused mcpServers {to_drop}")
            if APPLY:
                bak = backup_file(claude_json)
                for k in to_drop:
                    mcps.pop(k, None)
                out_txt = json.dumps(claude_json_data, indent=2) + "\n"
                atomic_write_text(claude_json, out_txt, expected_stat=claude_json_stat)
                restore_cmds.append(
                    f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(claude_json))} {sha256_text(out_txt)}"
                )
                mutated = True

    # ---- Step 4: Claude plugins & orphaned goal-loop Stop hook (~/.claude/settings.json) ----
    if claude_settings_data is not None:
        settings_changed = False
        ep = claude_settings_data.get("enabledPlugins") or {}
        if ep.get("vercel@claude-plugins-official") is True:
            log("CLAUDE-PLG", f"{claude_settings}: disable vercel@claude-plugins-official (36 unused skills + 4 SessionStart hooks)")
            ep["vercel@claude-plugins-official"] = False
            settings_changed = True

        hooks = claude_settings_data.get("hooks") or {}
        stop_hooks = hooks.get("Stop")
        if isinstance(stop_hooks, list):
            kept_groups = []
            removed_gl = 0
            for group in stop_hooks:
                if isinstance(group, dict) and isinstance(group.get("hooks"), list):
                    kept_cmds = []
                    for h in group["hooks"]:
                        cmd = str(h.get("command", "")) if isinstance(h, dict) else ""
                        if "goal-loop" in cmd and "stop_hook.py" in cmd:
                            removed_gl += 1
                        else:
                            kept_cmds.append(h)
                    if kept_cmds:
                        new_group = dict(group)
                        new_group["hooks"] = kept_cmds
                        kept_groups.append(new_group)
                else:
                    kept_groups.append(group)
            if removed_gl:
                log("CLAUDE-HK", f"{claude_settings}: remove {removed_gl} orphaned goal-loop Stop hook command(s)")
                hooks["Stop"] = kept_groups
                settings_changed = True

        if settings_changed and APPLY:
            bak = backup_file(claude_settings)
            out_txt = json.dumps(claude_settings_data, indent=2) + "\n"
            atomic_write_text(claude_settings, out_txt, expected_stat=claude_settings_stat)
            restore_cmds.append(
                f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(claude_settings))} {sha256_text(out_txt)}"
            )
            mutated = True

    # ---- Step 5: Codex plugins (~/.codex/config.toml) ----
    if codex_toml_txt is not None:
        pat = r'(\[plugins\."vibe-security-audit@personal"\]\s*\n\s*enabled\s*=\s*)true'
        if re.search(pat, codex_toml_txt):
            log("CODEX-PLG", f"{codex_toml}: disable vibe-security-audit@personal (unused since 2026-06-03); keep robinhood-trading MCP")
            if APPLY:
                bak = backup_file(codex_toml)
                out_txt = re.sub(pat, r"\1false", codex_toml_txt)
                atomic_write_text(codex_toml, out_txt, expected_stat=codex_toml_stat)
                restore_cmds.append(
                    f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(codex_toml))} {sha256_text(out_txt)}"
                )
                mutated = True

    # ---- Step 6: Claude CLAUDE.md + slim RTK.md ----
    claude_md = HOME / ".claude/CLAUDE.md"
    if claude_md.exists() and not claude_md.is_symlink():
        st = claude_md.stat()
        txt = claude_md.read_text(encoding="utf-8")
        if "@wsl-dev-serve.md" in txt:
            log("CLAUDE-MD", f"{claude_md}: replace always-on @wsl-dev-serve.md (2.5 KB) with 1-line conditional pointer")
            if APPLY:
                bak = backup_file(claude_md)
                new_txt = txt.replace(
                    "@wsl-dev-serve.md",
                    "WSL2 local preview servers: bind `0.0.0.0`, share `http://localhost:<port>`; if Windows loopback fails, read `~/.claude/wsl-dev-serve.md`.",
                )
                atomic_write_text(claude_md, new_txt, expected_stat=st)
                restore_cmds.append(
                    f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(claude_md))} {sha256_text(new_txt)}"
                )
                mutated = True

    claude_rtk = HOME / ".claude/RTK.md"
    if claude_rtk.exists() and not claude_rtk.is_symlink() and len(claude_rtk.read_text(encoding="utf-8")) > 350:
        st = claude_rtk.stat()
        log("CLAUDE-RTK", f"{claude_rtk}: slim to concise meta-commands (PreToolUse hook already rewrites Bash commands)")
        if APPLY:
            bak = backup_file(claude_rtk)
            out_txt = (
                "# RTK\n\n"
                "Shell commands are transparently rewritten by the Claude `PreToolUse` hook.\n"
                "Meta commands: `rtk gain`, `rtk gain --history`, `rtk proxy <cmd>` (raw unfiltered output).\n"
            )
            atomic_write_text(claude_rtk, out_txt, expected_stat=st)
            restore_cmds.append(
                f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(claude_rtk))} {sha256_text(out_txt)}"
            )
            mutated = True

    # ---- Step 7: Codex AGENTS.md (drop @DURABLE_LEARNING.md after promoting P-004/P-008/P-009) ----
    codex_md = HOME / ".codex/AGENTS.md"
    if codex_md.exists() and not codex_md.is_symlink():
        st = codex_md.stat()
        txt = codex_md.read_text(encoding="utf-8")
        dl_line = "@/home/wdong/.codex/policies/DURABLE_LEARNING.md\n"
        if dl_line in txt:
            log("CODEX-MD", f"{codex_md}: drop always-on @DURABLE_LEARNING.md (general rules promoted into shared coding-guidelines.md; history kept on disk)")
            if APPLY:
                bak = backup_file(codex_md)
                out_txt = txt.replace(dl_line, "")
                atomic_write_text(codex_md, out_txt, expected_stat=st)
                restore_cmds.append(
                    f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(codex_md))} {sha256_text(out_txt)}"
                )
                mutated = True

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
    existed_gemini = gemini_md.exists()
    if gemini_md.is_symlink():
        missing_g = []
    else:
        cur_gemini = gemini_md.read_text(encoding="utf-8") if existed_gemini else ""
        st_gemini = gemini_md.stat() if existed_gemini else None
        missing_g = [l for l in desired_gemini_lines if l and l not in cur_gemini]
    if missing_g:
        log("GEMINI-MD", f"{gemini_md}: add {len(missing_g)} shared instruction line(s) for parity with Claude & Codex")
        if APPLY:
            ensure_owner_dir(gemini_dir)
            bak = backup_file(gemini_md) if existed_gemini else None
            sep = "\n" if cur_gemini and not cur_gemini.endswith("\n") else ""
            out_txt = cur_gemini + sep + "\n".join(desired_gemini_lines) + "\n"
            atomic_write_text(gemini_md, out_txt, expected_stat=st_gemini)
            if bak is not None:
                restore_cmds.append(
                    f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(gemini_md))} {sha256_text(out_txt)}"
                )
            else:
                restore_cmds.append(f"safe_remove {shlex.quote(str(gemini_md))} {sha256_text(out_txt)}")
            mutated = True

    gemini_mcp = gemini_dir / "mcp_config.json"
    if gemini_mcp.exists() and not gemini_mcp.is_symlink() and gemini_mcp.stat().st_size == 0:
        st_gm = gemini_mcp.stat()
        log("GEMINI-MCP", f"{gemini_mcp}: initialize 0-byte file with valid JSON {{\"mcpServers\": {{}}}}")
        if APPLY:
            bak = backup_file(gemini_mcp)
            out_txt = '{\n  "mcpServers": {}\n}\n'
            atomic_write_text(gemini_mcp, out_txt, expected_stat=st_gm)
            restore_cmds.append(
                f"safe_restore {shlex.quote(str(bak))} {shlex.quote(str(gemini_mcp))} {sha256_text(out_txt)}"
            )
            mutated = True

finally:
    write_rollback_artifacts()

if APPLY:
    print("Applied. Next: run ./install.sh to prune removed maestro skill symlinks and link Gemini guidelines.")
else:
    print("\nDry-run complete — no files were modified. Re-run with --apply after reviewing.")
PY
