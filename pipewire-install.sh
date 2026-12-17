#!/usr/bin/env bash
# PipeWire is installed by ./install.sh. This name remains so older notes work.
cd "$(dirname "${BASH_SOURCE[0]}")"
exec ./install.sh "$@"
