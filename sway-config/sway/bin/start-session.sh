#!/bin/bash
# Started by Sway. A desktop with no battery, and a machine without Slack,
# still reaches a usable session.

run_bg() {
    "$@" >/dev/null 2>&1 &
}

for agent in \
    /usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1 \
    /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1 \
    /usr/libexec/polkit-gnome-authentication-agent-1 \
    /usr/libexec/polkit-mate-authentication-agent-1
do
    if [[ -x $agent ]]; then
        run_bg "$agent"
        break
    fi
done

command -v nm-applet >/dev/null && run_bg nm-applet
command -v xfce4-power-manager >/dev/null && run_bg xfce4-power-manager
command -v blueman-applet >/dev/null && run_bg blueman-applet
command -v copyq >/dev/null && run_bg copyq
command -v slack >/dev/null && run_bg slack

if command -v gsettings >/dev/null; then
    gsettings set org.gnome.desktop.interface gtk-theme 'Nordic' || true
    gsettings set org.gnome.desktop.interface icon-theme 'Nordzy-dark' || true
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' || true
    gsettings set org.gnome.desktop.interface gtk-application-prefer-dark-theme true || true
fi

mkdir -p "$HOME/Pictures/screenshots" "$HOME/Videos/recordings"
export XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-sway}"

# Waybar's bell talks to swaync. The Debian package starts it as a user
# service and that service owns the notification name. Starting a second
# copy here makes the service fail and stay failed.
if ! systemctl --user cat swaync.service >/dev/null 2>&1; then
    command -v swaync >/dev/null && run_bg swaync
fi

gamma="${XDG_CONFIG_HOME:-$HOME/.config}/gammastep/config.ini"
if [[ -f $gamma ]] && command -v gammastep >/dev/null; then
    run_bg gammastep -c "$gamma"
fi

# One portal start. The user units are preferred. The binaries are the fallback
# when this Debian release has no user unit yet.
if command -v dbus-update-activation-environment >/dev/null; then
    dbus-update-activation-environment --systemd \
        DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP >/dev/null 2>&1 || true
fi
if command -v systemctl >/dev/null; then
    systemctl --user import-environment \
        DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP >/dev/null 2>&1 || true
fi
started_portal=0
started_wlr=0
if command -v systemctl >/dev/null; then
    systemctl --user start xdg-desktop-portal.service >/dev/null 2>&1 && started_portal=1
    systemctl --user start xdg-desktop-portal-wlr.service >/dev/null 2>&1 && started_wlr=1
fi
if [[ $started_wlr -eq 0 ]]; then
    for portal in /usr/libexec/xdg-desktop-portal-wlr /usr/lib/xdg-desktop-portal-wlr; do
        if [[ -x $portal ]]; then
            run_bg "$portal"
            break
        fi
    done
fi
if [[ $started_portal -eq 0 ]]; then
    for portal in /usr/libexec/xdg-desktop-portal /usr/lib/xdg-desktop-portal; do
        if [[ -x $portal ]]; then
            run_bg "$portal"
            break
        fi
    done
fi

lock="$HOME/.config/sway/bin/lock.sh"
idle="$HOME/.config/sway/bin/idle-suspend.sh"
if [[ -x $lock ]] && command -v swayidle >/dev/null && command -v swaylock >/dev/null; then
    # Lock at 3 minutes. On battery, suspend at 15 minutes. Always lock before sleep.
    if [[ -x $idle ]]; then
        run_bg swayidle -w timeout 180 "$lock" timeout 900 "$idle" before-sleep "$lock"
    else
        run_bg swayidle -w timeout 180 "$lock" before-sleep "$lock"
    fi
fi

# Lid sleep stays with logind. xfce4-power-manager only does the battery tray.
if command -v xfconf-query >/dev/null; then
    (
        sleep 0.5
        xfconf-query -c xfce4-power-manager \
            -p /xfce4-power-manager/logind-handle-lid-switch -n -t bool -s true || true
        xfconf-query -c xfce4-power-manager \
            -p /xfce4-power-manager/lock-screen-suspend-hibernate -n -t bool -s false || true
    ) >/dev/null 2>&1 &
fi

if compgen -G '/sys/class/power_supply/BAT*' >/dev/null \
    && command -v libinput-gestures-setup >/dev/null; then
    run_bg libinput-gestures-setup start
fi

extra="${XDG_CONFIG_HOME:-$HOME/.config}/sway/config.d/autostart.cmds"
if [[ -f $extra ]]; then
    while IFS= read -r cmd || [[ -n $cmd ]]; do
        [[ -z $cmd || $cmd == \#* ]] && continue
        if [[ $cmd != *' '* ]] && ! command -v "$cmd" >/dev/null; then
            continue
        fi
        bash -c "$cmd" >/dev/null 2>&1 &
    done < "$extra"
fi

# Workspace 1 Terminator, 2 Brave, 3 VSCodium, 10 the password apps.
# Chromium is installed and also lands on workspace 2, but it does not start at login.
# The assign rules live in config.d/30-workspaces.conf.
open_app() {
    command -v "$1" >/dev/null || return 0
    run_bg "$@"
}
open_app terminator
open_app brave-browser
open_app codium
open_app keepassxc
open_app proton-pass
open_app proton-authenticator

