#!/usr/bin/env bash
# Keep per-repo agent instructions shared across Claude (CLAUDE.md), Codex (AGENTS.md),
# and Gemini / Antigravity (AGENTS.md or GEMINI.md).
# Whichever file exists becomes the single source of truth; missing siblings become
# relative symlinks so all three agents read and update the same repo instructions.
# Safe by design: never overwrites two differing real files.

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
  if cmp -s "$C" "$A"; then
    rm -f "$A"; link "$C" "$A"
  else
    echo "agent-context: both $C and $A exist with different content; leaving as-is" >&2
  fi
elif is_real "$C" && [ ! -e "$A" ] && [ ! -L "$A" ]; then
  link "$C" "$A"
elif is_real "$A" && [ ! -e "$C" ] && [ ! -L "$C" ]; then
  link "$A" "$C"
elif is_real "$G"; then
  [ -e "$A" ] || [ -L "$A" ] || link "$G" "$A"
  [ -e "$C" ] || [ -L "$C" ] || link "$G" "$C"
fi
exit 0
