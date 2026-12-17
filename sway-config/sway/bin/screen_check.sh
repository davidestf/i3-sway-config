#!/bin/bash
if [[ -n ${SWAYSOCK:-} ]] && command -v swaymsg >/dev/null; then
    swaymsg -t get_outputs
    exit 0
fi
if command -v xrandr >/dev/null; then
    xrandr --query | awk '/ connected/'
fi
