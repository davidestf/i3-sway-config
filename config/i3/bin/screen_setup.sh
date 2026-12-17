#!/bin/bash
# Old dock layout. It runs only when both of these output names are
# connected. Any other machine keeps the layout X chose.
# To pin a different computer, add machines/<hostname>/i3-screens.sh
# and run ./install.sh i3 again.
LAPTOP="eDP"
EXTERNAL="DisplayPort-6"

connected=$(xrandr --query 2>/dev/null | awk '/ connected/{print $1}')
if ! grep -qx "$LAPTOP" <<<"$connected" || ! grep -qx "$EXTERNAL" <<<"$connected"; then
    echo "screen_setup: $LAPTOP and $EXTERNAL are not both connected. Leaving the layout alone."
    exit 0
fi

xrandr --output "$LAPTOP" --primary --mode 1920x1200 --pos 0x0 \
       --output "$EXTERNAL" --mode 2560x1440 --pos 0x-1440
