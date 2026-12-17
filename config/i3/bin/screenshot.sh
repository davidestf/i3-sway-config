#!/bin/bash

mkdir -p "$HOME/Pictures/screenshots"
stamp="$(date +%Y-%m-%d_%H-%M-%S)"

case "$1" in
    full)
        file="$HOME/Pictures/screenshots/${stamp}_full.png"
        gnome-screenshot -f "$file"
        ;;
    current)
        file="$HOME/Pictures/screenshots/${stamp}_window.png"
        gnome-screenshot -w -f "$file"
        ;;
    *)
        file="$HOME/Pictures/screenshots/${stamp}_selection.png"
        gnome-screenshot -a -f "$file"
        ;;
esac

if [[ -f $file ]] && command -v xclip >/dev/null; then
    xclip -selection clipboard -t image/png -i "$file"
fi
if [[ -f $file ]] && command -v notify-send >/dev/null; then
    notify-send "Screenshot" "$file"
fi
