#!/bin/bash

# The laptop menu. Hibernate stays in the list. The glyphs are the ones
# on eclipse. Wofi reads the prompt from power.conf.
options=(
    "⭮ Cancel"
    "⏻ Shutdown"
    "⭘ Reboot"
    "⏾ Hibernate"
    "⏿ Suspend"
    "⇠ Logout"
    "🔒 Lock"

)

if [[ -z ${1:-} ]]; then
    selected=$(printf '%s\n' "${options[@]}" | wofi \
        --conf ~/.config/wofi/power.conf \
        --style ~/.config/wofi/power.css \
        --dmenu \
        --cache-file /dev/null \
        --prompt "Power Menu" \
        --width 200 \
        --height 340 \
        --hide-scroll \
        --insensitive \
        --define "matching=fuzzy")
else
    selected="$1"
fi

choice=$(printf '%s' "$selected" | sed 's/^[^ ]* //' | tr '[:upper:]' '[:lower:]')

case "$choice" in
    cancel|"")
        exit 0
        ;;
    shutdown)
        systemctl poweroff
        ;;
    reboot)
        systemctl reboot
        ;;
    hibernate)
        systemctl hibernate
        ;;
    suspend)
        systemctl suspend
        ;;
    logout)
        if [[ -n ${SWAYSOCK:-} ]]; then
            swaymsg exit
        else
            i3-msg exit
        fi
        ;;
    lock)
        "$HOME/.config/sway/bin/lock.sh"
        ;;
    *)
        exit 0
        ;;
esac
