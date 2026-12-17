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

# Workspace 1 is one Terminator, with Joplin stacked behind it.
# Workspace 2 is Brave, with Slack stacked behind it. 3 is VSCodium,
# 10 the password apps. Chromium is installed and also lands on workspace 2,
# but it does not start at login. The stacks are applied by
# layout_login_windows once the windows exist.
# The assign rules live in config.d/30-workspaces.conf.
open_app() {
    command -v "$1" >/dev/null || return 0
    run_bg "$@"
}
open_app terminator
if [[ -x $HOME/.joplin/joplin.sh ]]; then
    run_bg "$HOME/.joplin/joplin.sh"
fi
open_app brave-browser
open_app codium
open_app keepassxc
open_app proton-pass
open_app proton-authenticator

# Brave, Slack, and Joplin map late, and they sometimes destroy that first
# window and open another. One early pass leaves the new window in the
# default side-by-side split. This watches for about two minutes and puts
# the stack back when that happens, then stops so later windows are left alone.
layout_login_windows() {
    (
        trap '' HUP
        local log="${XDG_RUNTIME_DIR:-/tmp}/sway-layout.log"
        local i focus_ws pw_done=0 stable=0 state ws1 ws2 pw
        local behind_class behind_app front_app front_class scratch dest class app cmd
        echo "started" > "$log"

        focused_name() {
            swaymsg -t get_workspaces | jq -r 'first(.[] | select(.focused) | .name)'
        }
        move_to() {
            dest="$1" class="$2" app="$3"
            [[ -n $class ]] && swaymsg "[class=\"$class\"] move container to workspace $dest" >/dev/null
            [[ -n $app ]] && swaymsg "[app_id=\"$app\"] move container to workspace $dest" >/dev/null
        }
        # behind is moved first so it sits under the front window.
        stack_pair() {
            local ws="$1"
            behind_class="$2" behind_app="$3" front_app="$4" front_class="$5" scratch="$6"
            focus_ws=$(focused_name)
            move_to "$scratch" "$behind_class" "$behind_app"
            move_to "$scratch" "$front_class" "$front_app"
            move_to "$ws" "$behind_class" "$behind_app"
            move_to "$ws" "$front_class" "$front_app"
            cmd=""
            [[ -n $front_app ]] && cmd+="[app_id=\"$front_app\"] focus; "
            [[ -n $front_class ]] && cmd+="[class=\"$front_class\"] focus; "
            swaymsg "${cmd}focus parent; layout stacking; ${cmd}" >/dev/null
            [[ -n $focus_ws ]] && swaymsg "workspace $focus_ws" >/dev/null
        }
        layout_passwords() {
            focus_ws=$(focused_name)
            for app in org.keepassxc.KeePassXC proton-pass proton-authenticator; do
                swaymsg "[app_id=\"$app\"] move container to workspace pw-layout" >/dev/null
            done
            for app in org.keepassxc.KeePassXC proton-pass proton-authenticator; do
                swaymsg "[app_id=\"$app\"] move container to workspace 10" >/dev/null
            done
            swaymsg '[app_id="proton-authenticator"] move down' >/dev/null
            if [[ -n $focus_ws && $focus_ws != 10 ]]; then
                swaymsg "workspace $focus_ws" >/dev/null
            fi
        }

        for i in $(seq 1 60); do
            state=$(swaymsg -t get_tree | jq -r '
                def term: .app_id? == "terminator" or (.window_properties.class? == "Terminator");
                def joplin: .app_id? == "Joplin" or .app_id? == "joplin" or (.window_properties.class? == "Joplin");
                def slack: .app_id? == "slack" or (.window_properties.class? == "Slack");
                def brave: .app_id? == "brave-browser" or (.window_properties.class? == "Brave-browser");
                def stack_state($n; front; back):
                    if ([.. | objects | select(.type? == "workspace" and .name? == $n) | .. | objects | select(front)] | length) == 0
                       or ([.. | objects | select(.type? == "workspace" and .name? == $n) | .. | objects | select(back)] | length) == 0
                    then "wait"
                    else
                        (first(.. | objects | select(.type? == "workspace" and .name? == $n))) as $w
                        | if $w.layout != "stacked" then "split"
                          elif ([$w.nodes[]? | select(.id == $w.focus[0]) | select(front)] | length) > 0 then "ok"
                          else "front"
                          end
                    end;
                def pw:
                    [.. | objects | select(
                        .app_id? == "org.keepassxc.KeePassXC"
                        or .app_id? == "proton-pass"
                        or .app_id? == "proton-authenticator"
                    ) | .app_id] | unique | length;
                [
                    stack_state("1"; term; joplin),
                    stack_state("2"; brave; slack),
                    (if pw == 3 then "ready" else "wait" end)
                ] | @tsv
            ')
            IFS=$'\t' read -r ws1 ws2 pw <<< "$state"
            if [[ $pw_done == 0 && $pw == ready ]]; then
                layout_passwords
                pw_done=1
                stable=0
                echo "password layout" >> "$log"
            fi
            # "front" means the stack exists but the wrong window is visible.
            # Correct that only while the apps are still opening. After that,
            # only a side-by-side split is put back, so looking at Joplin or
            # Slack is left alone.
            if [[ $ws1 == split || ( $ws1 == front && $i -le 10 ) ]]; then
                stack_pair 1 Joplin "" terminator "" layout-ws1
                stable=0
                echo "workspace 1 $ws1" >> "$log"
            fi
            if [[ $ws2 == split || ( $ws2 == front && $i -le 10 ) ]]; then
                stack_pair 2 "" slack brave-browser "" layout-ws2
                stable=0
                echo "workspace 2 $ws2" >> "$log"
            fi
            if [[ $pw_done == 1 && $ws1 != split && $ws1 != wait && $ws2 != split && $ws2 != wait ]]; then
                stable=$((stable + 1))
                # Stay correct for a while, so a window that gets replaced
                # a few seconds later is stacked too.
                if [[ $stable -ge 8 && $i -ge 30 ]]; then
                    echo "stable at $i" >> "$log"
                    break
                fi
            else
                stable=0
            fi
            sleep 2
        done
        echo "stopped at $i ws1=$ws1 ws2=$ws2 pw_done=$pw_done" >> "$log"
    ) &
}
layout_login_windows

