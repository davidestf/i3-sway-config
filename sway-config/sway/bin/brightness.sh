#!/bin/bash
# Works on whatever backlight the kernel exposes. A desktop with no
# backlight exits quietly.
command -v brightnessctl >/dev/null || exit 0
case "$1" in
    up) brightnessctl set 10%+ ;;
    down) brightnessctl set 10%- ;;
esac
