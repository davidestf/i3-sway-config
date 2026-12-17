#!/bin/bash
# The i3 session grays the screen with a picom shader.
# Sway has no equivalent output filter, so the key tells you that.
if command -v notify-send >/dev/null; then
    notify-send "Sway" "Grayscale runs on i3 (picom). Sway cannot apply that filter."
fi
exit 0
