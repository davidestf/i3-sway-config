#!/bin/bash
# One lock screen for Sway and i3. The image is the laptop lock frame.
img="${XDG_CONFIG_HOME:-$HOME/.config}/sway/wallpapers/lock.png"
[[ -f $img ]] || img="${XDG_CONFIG_HOME:-$HOME/.config}/sway/wallpapers/gruvy-night.jpg"

if [[ -n ${SWAYSOCK:-} ]] && command -v swaylock >/dev/null; then
    swaylock -f -i "$img" --scaling fill
elif command -v i3lock >/dev/null; then
    i3lock -i "$img" || i3lock -c 2E3440
fi
