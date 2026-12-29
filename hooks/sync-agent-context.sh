#!/usr/bin/env bash
# Keep per-repo agent instructions shared across Claude (CLAUDE.md), Codex (AGENTS.md),
# and Gemini / Antigravity (AGENTS.md or GEMINI.md).
# Links missing sibling files to whichever real instruction file exists; never modifies
# or replaces existing regular files (so clean git checkouts never get unexpected type changes).

set -u
dir="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$dir" 2>/dev/null || exit 0

# Only operate inside a git repo, to avoid touching arbitrary directories.
git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

C="CLAUDE.md"
A="AGENTS.md"
G="GEMINI.md"

link() {  # link <target_existing> <new_symlink>
  ln -s "$1" "$2" && echo "agent-context: linked $2 -> $1"
}

is_real() { [ -f "$1" ] && [ ! -L "$1" ]; }

# Antigravity/Gemini reads AGENTS.md natively, so AGENTS.md + CLAUDE.md covers all three
# agents without cluttering repos with a third file. If a repo ONLY has GEMINI.md, link
# AGENTS.md and CLAUDE.md to it.
if is_real "$C" && is_real "$A"; then
  # Both exist as regular files; leave tracked files intact.
  exit 0
elif is_real "$C" && [ ! -e "$A" ] && [ ! -L "$A" ]; then
  link "$C" "$A"
elif is_real "$A" && [ ! -e "$C" ] && [ ! -L "$C" ]; then
  link "$A" "$C"
elif is_real "$G"; then
  [ -e "$A" ] || [ -L "$A" ] || link "$G" "$A"
  [ -e "$C" ] || [ -L "$C" ] || link "$G" "$C"
fi
exit 0
