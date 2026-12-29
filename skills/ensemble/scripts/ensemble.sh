#!/usr/bin/env bash
# Compatibility launcher so existing ~/.local/bin/ensemble symlinks keep working
# between `git pull` and `./install.sh` (which repoints ~/.local/bin/ensemble -> bin/ensemble).
set -e
src="${BASH_SOURCE[0]}"
while [ -L "$src" ]; do
  dir="$(cd -P "$(dirname "$src")" && pwd)"
  src="$(readlink "$src")"
  case "$src" in /*) ;; *) src="$dir/$src" ;; esac
done
repo="$(cd -P "$(dirname "$src")/../../.." && pwd)"
exec "$repo/bin/ensemble" "$@"
