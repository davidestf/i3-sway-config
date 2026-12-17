#!/usr/bin/env bash
# Screen sharing portals are installed by ./install.sh sway.
# This no longer appends the same lines to the Sway config on every run.
cd "$(dirname "${BASH_SOURCE[0]}")"
exec ./install.sh sway "$@"
