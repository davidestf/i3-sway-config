#!/bin/bash
# Print one GPU temperature, or exit 1 when this machine has no readable sensor.
# Waybar hides custom/gputemp on a non-zero exit, so a laptop without a GPU
# keeps the slot out of the bar.

read_nvidia() {
    command -v nvidia-smi >/dev/null || return 1
    local t
    t=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null \
        | head -1 | tr -cd '0-9.')
    [[ $t =~ ^[0-9] ]] || return 1
    printf '%s°C\n' "$t"
}

read_sensors() {
    command -v sensors >/dev/null || return 1
    local t
    # amdgpu reports edge (then junction). nouveau, radeon, and some Intel
    # chips report temp1. The ThinkPad ACPI "GPU: N/A" line is not a chip.
    t=$(sensors 2>/dev/null | awk '
        # A chip header has no colon. A reading such as "edge:" must not
        # clear the chip, or the temperature on the next field is skipped.
        /^[^[:space:]]/ && index($1, ":") == 0 {
            chip=$1
            gpu = (chip ~ /^(amdgpu|nouveau|radeon|i915|xe)-/)
            next
        }
        gpu && $1 ~ /^(edge|junction|temp1):$/ {
            v=$2
            gsub(/[+°C]/, "", v)
            if (v ~ /^[0-9]/) { print v; exit }
        }
    ')
    [[ $t =~ ^[0-9] ]] || return 1
    printf '%s°C\n' "$t"
}

read_nvidia || read_sensors || exit 1
