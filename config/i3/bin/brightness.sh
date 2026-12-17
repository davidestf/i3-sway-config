#!/bin/bash
# Prefer the kernel backlight. Fall back to the connected internal panel,
# whatever name this machine gives it (eDP, eDP-1, ...).
if command -v brightnessctl >/dev/null; then
    case "$1" in
        up) brightnessctl set 10%+ ;;
        down) brightnessctl set 10%- ;;
    esac
    exit 0
fi

command -v xrandr >/dev/null || exit 0
output=$(xrandr --query | awk '/eDP[^ ]* connected/{print $1; exit}')
[[ -z $output ]] && exit 0

current=$(xrandr --verbose | awk '/Brightness/{print $2; exit}')
[[ -z $current ]] && current=1
delta=0.1
[[ $1 == down ]] && delta=-0.1
new=$(awk -v c="$current" -v d="$delta" 'BEGIN{n=c+d; if(n<0.1)n=0.1; if(n>1)n=1; print n}')
xrandr --output "$output" --brightness "$new"
