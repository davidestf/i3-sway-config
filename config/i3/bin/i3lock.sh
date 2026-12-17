#!/bin/bash

case "$1" in
    lock)
        img="$HOME/.config/sway/wallpapers/lock.png"
        if [[ -f $img ]]; then
            i3lock -i "$img" || i3lock -c 2E3440
        else
            i3lock -c 2E3440
        fi
        ;;
    logout)
        i3-msg exit
        ;;
    suspend)
        systemctl suspend
        ;;
    hibernate)
        systemctl hibernate
        ;;
    reboot)
        systemctl reboot
        ;;
    shutdown)
        systemctl poweroff
        ;;
    *)
        echo "Usage: $0 {lock|logout|suspend|hibernate|reboot|shutdown}"
        exit 2
esac
