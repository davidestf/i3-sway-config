#!/bin/bash
# Suspend only on battery. A desktop, or a laptop on mains, stays awake.
# Closing the lid is handled by logind and still suspends.

compgen -G '/sys/class/power_supply/BAT*' >/dev/null || exit 0

for supply in /sys/class/power_supply/*; do
    [[ -f $supply/type && -f $supply/online ]] || continue
    kind="$(cat "$supply/type")"
    if [[ $kind == Mains || $kind == USB ]] && [[ $(cat "$supply/online") == 1 ]]; then
        exit 0
    fi
done

exec systemctl suspend
