#!/bin/bash
# region: select an area and annotate in swappy
# save-region: select an area, save it, and copy it
# output: the focused screen
# all: every screen

mode="${1:-region}"
dir="$HOME/Pictures/screenshots"
mkdir -p "$dir"
file="$dir/$(date +%Y-%m-%d-%H%M%S).png"

finish() {
    if [[ ! -f $file ]]; then
        return 1
    fi
    if command -v wl-copy >/dev/null; then
        wl-copy < "$file"
    fi
    command -v notify-send >/dev/null && notify-send "Screenshot" "$file"
}

case "$mode" in
    region)
        geom="$(slurp)" || exit 0
        grim -g "$geom" - | swappy -f -
        ;;
    save-region)
        geom="$(slurp)" || exit 0
        grim -g "$geom" "$file" && finish
        ;;
    output)
        name="$(swaymsg -t get_outputs | jq -r '.[] | select(.focused) | .name')"
        grim -o "$name" "$file" && finish
        ;;
    all)
        grim "$file" && finish
        ;;
    *)
        echo "Usage: screenshot.sh region|save-region|output|all" >&2
        exit 1
        ;;
esac
