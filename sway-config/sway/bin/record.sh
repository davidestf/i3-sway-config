#!/bin/bash
# Toggle a screen recording. The first press selects an area. The next press
# stops and closes the file. System sound is recorded from the speaker monitor.
# The microphone is left for OBS.

dir="$HOME/Videos/recordings"
mkdir -p "$dir"
note="${XDG_RUNTIME_DIR:-/tmp}/wf-recorder.path"

if pgrep -x wf-recorder >/dev/null; then
    pkill -INT -x wf-recorder
    saved="$(cat "$note" 2>/dev/null || true)"
    command -v notify-send >/dev/null && notify-send "Recording stopped" "${saved:-$dir}"
    exit 0
fi

command -v slurp >/dev/null || exit 1
command -v wf-recorder >/dev/null || exit 1
geom="$(slurp)" || exit 0

file="$dir/$(date +%Y-%m-%d-%H%M%S).mp4"
printf '%s\n' "$file" > "$note"

audio=()
if command -v pactl >/dev/null; then
    sink="$(pactl get-default-sink 2>/dev/null || true)"
    if [[ -n $sink ]]; then
        audio=(-a "${sink}.monitor")
    fi
fi

command -v notify-send >/dev/null && notify-send "Recording" "Super+Alt+r stops it"

if [[ -r /dev/dri/renderD128 ]]; then
    wf-recorder -g "$geom" "${audio[@]}" -c h264_vaapi -d /dev/dri/renderD128 -x nv12 -f "$file" \
        && exit 0
    rm -f "$file"
fi
exec wf-recorder -g "$geom" "${audio[@]}" -f "$file"
