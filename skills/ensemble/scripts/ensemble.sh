#!/usr/bin/env bash
# Compatibility launcher so existing ~/.local/bin/ensemble symlinks keep working
# between `git pull` and `./install.sh` (which repoints ~/.local/bin/ensemble -> bin/ensemble).
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/bin/ensemble" "$@"
