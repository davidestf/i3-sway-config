#!/usr/bin/env bash
# Kept so the old command still works. The real installer is ./install.sh.
cd "$(dirname "${BASH_SOURCE[0]}")"
exec ./install.sh sway "$@"
