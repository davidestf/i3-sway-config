#!/usr/bin/env bash
# One command after a Debian install.
# Screen names, the bar, and extra apps come from machines/<hostname>/ when
# that directory exists. Any other computer gets the same tools and a
# layout that follows the monitors that are actually plugged in.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="$(hostname -s)"
HOST_DIR="$ROOT/machines/$HOST"

DRY=0
DESKTOP_ONLY=0
CAPTURE=0
LOGIN_SHELL=""
WM=""
DM=""

usage() {
    cat <<'EOF'
Usage: ./install.sh [sway|i3|both] [options]

Installs the desktop and the daily tools. Run it from a clone of this
repo on Debian. It is safe to run again: existing configs are renamed
with a timestamp before they are replaced.

  sway, i3, both     Which session to install. Default: machines/<hostname>/wm,
                     or sway when that file does not exist.
  --desktop-only     Skip Docker, Ansible, Go, and the other work tools.
  --dm NAME          Login screen: gdm, lightdm, or sddm. The default is
                     GDM, and only when the machine has no login screen yet.
                     GDM also installs GNOME Shell. The login session is still
                     Sway, or i3 when that is what you installed. An existing
                     login screen stays unless you pass --dm.
  --login-shell zsh  Make zsh the login shell. Terminator already runs zsh
                     without this.
  --capture          Record the screens plugged in right now into
                     machines/<hostname>/outputs.conf. Do this from inside Sway.
  --dry-run          Print the plan. Change nothing.
  -h, --help

Examples:
  ./install.sh
  ./install.sh i3
  ./install.sh sway --desktop-only
  ./install.sh --dm gdm
  ./install.sh --capture
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        sway|i3|both) WM="$1" ;;
        --desktop-only) DESKTOP_ONLY=1 ;;
        --dm)
            shift
            DM="${1:-}"
            case "$DM" in
                lightdm|gdm|gdm3|sddm) ;;
                *) echo "Use --dm lightdm, gdm, or sddm"; exit 2 ;;
            esac
            [[ $DM == gdm3 ]] && DM=gdm
            ;;
        --login-shell)
            shift
            LOGIN_SHELL="${1:-}"
            [[ $LOGIN_SHELL == zsh ]] || { echo "Only --login-shell zsh is supported"; exit 2; }
            ;;
        --capture) CAPTURE=1 ;;
        --dry-run) DRY=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1"; usage; exit 2 ;;
    esac
    shift
done

if [[ -z $WM && -f $HOST_DIR/wm ]]; then
    WM="$(tr -d '[:space:]' < "$HOST_DIR/wm")"
fi
WM="${WM:-sway}"
case "$WM" in
    sway|i3|both) ;;
    *) echo "Unknown session '$WM' in $HOST_DIR/wm"; exit 2 ;;
esac

log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

run() {
    if [[ $DRY -eq 1 ]]; then
        printf 'dry-run:'
        printf ' %q' "$@"
        printf '\n'
        return 0
    fi
    "$@"
}

collect_packages() {
    local f line
    PKGS=()
    for f in "$@"; do
        [[ -f $f ]] || continue
        while IFS= read -r line || [[ -n $line ]]; do
            [[ $line =~ ^[[:space:]]*# ]] && continue
            [[ -z ${line//[[:space:]]/} ]] && continue
            PKGS+=("$line")
        done < "$f"
    done
}

package_known() {
    # apt-cache show succeeds for names that are only mentioned by another
    # package. A real package has a candidate other than "(none)".
    local candidate
    candidate="$(apt-cache policy "$1" 2>/dev/null | awk '/^  Candidate:/ {print $2; exit}')"
    [[ -n $candidate && $candidate != "(none)" ]]
}

# Install the first package this Debian release actually ships.
install_one_of() {
    local p
    for p in "$@"; do
        if package_known "$p"; then
            install_packages "$p"
            return 0
        fi
    done
    warn "not in this Debian release, skipped: $*"
}

install_packages() {
    local -a known=() missing=()
    local p
    for p in "$@"; do
        if package_known "$p"; then
            known+=("$p")
        else
            missing+=("$p")
        fi
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "not in this Debian release, skipped: ${missing[*]}"
    fi
    if [[ ${#known[@]} -eq 0 ]]; then
        return 0
    fi
    log "Installing ${#known[@]} packages"
    if [[ $DRY -eq 1 ]]; then
        printf '   %s\n' "${known[@]}"
        return 0
    fi
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${known[@]}"
}

backup_path() {
    local dest="$1"
    if [[ -e $dest || -L $dest ]]; then
        local bak="${dest}.bak.$(date +%Y%m%d%H%M%S)"
        log "Keeping the old copy at $bak"
        run mv "$dest" "$bak"
    fi
}

install_file() {
    local src="$1" dest="$2"
    [[ -f $src ]] || { warn "missing $src"; return 0; }
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install $src -> $dest"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    backup_path "$dest"
    cp -a "$src" "$dest"
}

install_tree() {
    local src="$1" dest="$2"
    [[ -d $src ]] || { warn "missing $src"; return 0; }
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install $src -> $dest"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    backup_path "$dest"
    mkdir -p "$dest"
    cp -a "$src"/. "$dest"/
}

add_vscodium_repo() {
    local arch list key
    arch="$(dpkg --print-architecture)"
    case "$arch" in
        amd64|arm64) ;;
        *) warn "VSCodium repo is not set up for $arch"; return 0 ;;
    esac
    list=/etc/apt/sources.list.d/vscodium.list
    if [[ -f $list ]] || package_known codium; then
        return 0
    fi
    log "Adding the VSCodium apt repo"
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: write $list"
        REPO_ADDED=1
        return 0
    fi
    key=/usr/share/keyrings/vscodium-archive-keyring.gpg
    if ! curl -fsSL https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg \
        | sudo gpg --batch --yes --dearmor -o "$key"; then
        warn "Could not add VSCodium. codium will be skipped."
        return 0
    fi
    echo "deb [arch=${arch} signed-by=${key}] https://download.vscodium.com/debs vscodium main" \
        | sudo tee "$list" >/dev/null
    REPO_ADDED=1
}

dm_installed() {
    dpkg -s "$1" 2>/dev/null | grep -q '^Status: install ok installed'
}

# GDM is the default. It depends on gnome-shell. DefaultSession is set to
# the window manager so a new login does not open the GNOME overview.
ensure_display_manager() {
    local chosen="$DM"
    if [[ -z $chosen ]]; then
        local dm
        for dm in lightdm gdm3 sddm; do
            if dm_installed "$dm"; then
                log "Login screen already installed: $dm"
                return 0
            fi
        done
        chosen=gdm
    fi

    local select="$chosen"
    [[ $chosen == gdm ]] && select=gdm3
    case "$chosen" in
        lightdm) log "Installing LightDM. GNOME is not installed." ;;
        gdm) log "Installing GDM. Debian installs GNOME Shell with gdm3." ;;
        sddm) log "Installing SDDM." ;;
    esac
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: login screen $chosen"
        return 0
    fi

    echo "${select} shared/default-x-display-manager select ${select}" \
        | sudo debconf-set-selections
    case "$chosen" in
        lightdm)
            # Recommends of slick-greeter pull in a settings app and unrelated
            # tools. xserver-xorg stays on the normal install: without it there
            # is no /usr/bin/X and LightDM never shows the greeter.
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
                lightdm slick-greeter
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y xserver-xorg
            ;;
        gdm) install_packages gdm3 ;;
        sddm) install_packages sddm ;;
    esac

    if [[ $chosen == gdm ]]; then
        local session=sway
        [[ $WM == i3 ]] && session=i3
        local conf=/etc/gdm3/daemon.conf
        if [[ -f $conf ]] && grep -q '^DefaultSession=' "$conf"; then
            sudo sed -i "s/^DefaultSession=.*/DefaultSession=${session}.desktop/" "$conf"
        elif [[ -f $conf ]] && grep -q '^#DefaultSession=' "$conf"; then
            sudo sed -i "s/^#DefaultSession=.*/DefaultSession=${session}.desktop/" "$conf"
        elif [[ -f $conf ]] && grep -q '^\[daemon\]' "$conf"; then
            sudo sed -i "/^\[daemon\]/a DefaultSession=${session}.desktop" "$conf"
        else
            printf '[daemon]\nDefaultSession=%s.desktop\n' "$session" | sudo tee -a "$conf" >/dev/null
        fi
        # Session is the Wayland name. Leaving it empty makes GDM open GNOME.
        sudo python3 - "$USER" "$session" <<'PY'
import sys
from pathlib import Path
user, session = sys.argv[1], sys.argv[2]
path = Path("/var/lib/AccountsService/users") / user
path.parent.mkdir(parents=True, exist_ok=True)
lines = path.read_text().splitlines() if path.exists() else ["[User]"]
lines = [ln for ln in lines if not ln.startswith(("Session=", "XSession="))]
if not any(ln.strip() == "[User]" for ln in lines):
    lines.insert(0, "[User]")
out = []
done = False
for ln in lines:
    out.append(ln)
    if ln.strip() == "[User]" and not done:
        out.append(f"Session={session}")
        out.append(f"XSession={session}")
        done = True
path.write_text("\n".join(out) + "\n")
path.chmod(0o644)
PY
    fi

    if [[ $chosen == lightdm ]]; then
        local session=sway
        [[ $WM == i3 ]] && session=i3
        sudo mkdir -p /etc/lightdm/lightdm.conf.d /usr/share/backgrounds/i3-sway-config
        if [[ -f $ROOT/sway-config/sway/wallpapers/gruvy-night.jpg ]]; then
            sudo cp "$ROOT/sway-config/sway/wallpapers/gruvy-night.jpg" \
                /usr/share/backgrounds/i3-sway-config/login.jpg
            sudo chmod 644 /usr/share/backgrounds/i3-sway-config/login.jpg
        fi
        # Debian's default wrapper is /etc/X11/Xsession. That runs xrdb and
        # xhost, which fail for Sway, and it starts a second ssh-agent.
        # i3 still needs Xsession.
        sudo tee /etc/lightdm/i3-sway-session >/dev/null <<'EOF'
#!/bin/sh
case "$1" in
    sway)
        # The greeter's DISPLAY is closed as Sway starts. Leaving it set
        # makes Terminator and other programs attach to a dead X server.
        unset DISPLAY
        exec "$@"
        ;;
    *) exec /etc/X11/Xsession "$@" ;;
esac
EOF
        sudo chmod 755 /etc/lightdm/i3-sway-session
        sudo tee /etc/lightdm/lightdm.conf.d/50-desktop.conf >/dev/null <<EOF
[Seat:*]
greeter-session=slick-greeter
greeter-hide-users=false
user-session=${session}
session-wrapper=/etc/lightdm/i3-sway-session
EOF
        # slick-greeter is still LightDM. The Debian gtk greeter is the white
        # box on the blue waves. This one is dark and uses the session wallpaper.
        sudo tee /etc/lightdm/slick-greeter.conf >/dev/null <<EOF
[Greeter]
background=/usr/share/backgrounds/i3-sway-config/login.jpg
background-color=#2e3440
draw-user-backgrounds=false
draw-grid=false
theme-name=Nordic
icon-theme-name=Nordzy-dark
font-name=Sans 11
show-hostname=true
content-align=center
clock-format=%a %-d %b, %H:%M
EOF
        # logind answers "challenge" while another session is open (SSH, a
        # leftover tty). slick-greeter then draws the shutdown question with
        # no buttons. The greeter user is allowed to power the machine off.
        sudo mkdir -p /etc/polkit-1/rules.d
        sudo tee /etc/polkit-1/rules.d/49-lightdm-power.rules >/dev/null <<'EOF'
polkit.addRule(function(action, subject) {
    if (subject.user != "lightdm")
        return;
    var allowed = [
        "org.freedesktop.login1.power-off",
        "org.freedesktop.login1.power-off-multiple-sessions",
        "org.freedesktop.login1.reboot",
        "org.freedesktop.login1.reboot-multiple-sessions",
        "org.freedesktop.login1.suspend",
        "org.freedesktop.login1.suspend-multiple-sessions",
        "org.freedesktop.login1.hibernate",
        "org.freedesktop.login1.hibernate-multiple-sessions"
    ];
    for (var i = 0; i < allowed.length; i++) {
        if (action.id == allowed[i])
            return polkit.Result.YES;
    }
});
EOF
        sudo chmod 644 /etc/polkit-1/rules.d/49-lightdm-power.rules
    fi

    # --dm replaces another login screen. A plain run leaves one that is
    # already there, so this laptop keeps GDM.
    if [[ -n $DM ]]; then
        local other
        for other in lightdm gdm3 sddm; do
            [[ $other == "$select" ]] && continue
            if dm_installed "$other"; then
                # gnome-core depends on gdm3. Removing it would remove GNOME.
                if [[ $other == gdm3 ]] && dm_installed gnome-core; then
                    warn "gnome-core is installed, so gdm3 stays on disk. The login screen in use is ${select}."
                    sudo systemctl disable gdm3 >/dev/null 2>&1 || true
                    continue
                fi
                log "Removing $other"
                sudo DEBIAN_FRONTEND=noninteractive apt-get remove -y "$other" \
                    || warn "$other was not removed"
            fi
        done
        if [[ $chosen != gdm ]] && ! dm_installed gnome-core; then
            if dm_installed gnome-shell; then
                log "Removing gnome-shell. It was installed with GDM."
                sudo DEBIAN_FRONTEND=noninteractive apt-get remove -y gnome-shell \
                    || warn "gnome-shell was not removed"
            fi
            sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove -y || true
            # Autoremove can drop this when gnome-shell was what pulled it in.
            install_packages gstreamer1.0-pipewire
        fi
    fi

    local bin="/usr/sbin/${select}"
    [[ $select == sddm ]] && bin=/usr/bin/sddm
    echo "$bin" | sudo tee /etc/X11/default-display-manager >/dev/null
    # Debian starts whichever unit this link names. gdm.service has no
    # [Install] section, so systemctl enable gdm3 does not create it.
    # Removing the previous login screen deletes the link. The unit name
    # is the binary's basename: gdm3.service points at gdm.service.
    local unit="/lib/systemd/system/$(basename "$bin").service"
    if [[ -e $unit ]]; then
        sudo ln -sfn "$unit" /etc/systemd/system/display-manager.service
        sudo systemctl daemon-reload
        sudo systemctl restart display-manager.service \
            || warn "The login screen did not start"
    else
        warn "No login service at $unit"
    fi
}

enable_pipewire() {
    [[ $DRY -eq 1 ]] && return 0
    # sudo avoids the polkit "reload-daemon" prompt. Over SSH that prompt
    # asks for the root password, which a cloud image does not have.
    sudo systemctl enable --now bluetooth >/dev/null 2>&1 || true
    [[ -n ${XDG_RUNTIME_DIR:-} ]] || return 0
    systemctl --user enable --now pipewire pipewire-pulse wireplumber >/dev/null 2>&1 || true
}

# A laptop suspends on the lid and on the power key, then hibernates after
# one hour if swap is present. A desktop is left on the distribution default.
# This does not change the kernel resume device.
configure_sleep() {
    [[ $DRY -eq 1 ]] && echo "dry-run: laptop lid suspends, then hibernates after one hour when swap exists" && return 0
    compgen -G '/sys/class/power_supply/BAT*' >/dev/null || return 0
    sudo mkdir -p /etc/systemd/logind.conf.d /etc/systemd/sleep.conf.d
    local lid_action
    if swapon --noheadings 2>/dev/null | grep -q .; then
        lid_action=suspend-then-hibernate
        sudo tee /etc/systemd/sleep.conf.d/laptop.conf >/dev/null <<'EOF'
[Sleep]
AllowSuspend=yes
AllowHibernation=yes
AllowSuspendThenHibernate=yes
HibernateDelaySec=3600
EOF
    else
        lid_action=suspend
    fi
    sudo tee /etc/systemd/logind.conf.d/laptop.conf >/dev/null <<EOF
[Login]
HandlePowerKey=${lid_action}
HandleLidSwitch=${lid_action}
HandleLidSwitchExternalPower=${lid_action}
HandleLidSwitchDocked=ignore
EOF
}

# The shared layout is gb. Sway sets it again in 20-input.conf.
# GDM and LightDM both read this system keymap for the login screen.
configure_keyboard() {
    [[ $DRY -eq 1 ]] && echo "dry-run: keyboard layout gb" && return 0
    if command -v localectl >/dev/null; then
        sudo localectl set-x11-keymap gb pc105 >/dev/null 2>&1 || true
    fi
    if [[ -f /etc/default/keyboard ]] && grep -q '^XKBLAYOUT=' /etc/default/keyboard; then
        sudo sed -i 's/^XKBLAYOUT=.*/XKBLAYOUT="gb"/' /etc/default/keyboard
    fi
}

# QEMU package names follow the CPU. qemu-kvm is only a virtual name here.
install_virt_host() {
    [[ $DESKTOP_ONLY -eq 1 ]] && return 0
    local arch
    arch="$(dpkg --print-architecture)"
    case "$arch" in
        amd64) install_packages qemu-system-x86 ovmf ;;
        arm64) install_packages qemu-system-arm qemu-efi-aarch64 ;;
        *) warn "No KVM emulator selected for $arch" ;;
    esac
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: load the KVM module, enable libvirtd, autostart the default NAT network, add $USER to libvirt and kvm"
        return 0
    fi
    local kvm_mod=""
    case "$arch" in
        amd64)
            if grep -q svm /proc/cpuinfo; then
                kvm_mod=kvm_amd
            elif grep -q vmx /proc/cpuinfo; then
                kvm_mod=kvm_intel
            fi
            ;;
        arm64) kvm_mod=kvm ;;
    esac
    if [[ -n $kvm_mod ]]; then
        if [[ ! -e /dev/kvm ]]; then
            sudo modprobe "$kvm_mod" || warn "KVM module $kvm_mod did not load. Check that virtualization is enabled in the BIOS."
        fi
        if [[ ! -e /etc/modules-load.d/kvm.conf ]] || ! grep -qx "$kvm_mod" /etc/modules-load.d/kvm.conf 2>/dev/null; then
            echo "$kvm_mod" | sudo tee /etc/modules-load.d/kvm.conf >/dev/null
        fi
    elif [[ $arch == amd64 || $arch == arm64 ]]; then
        warn "This CPU has no hardware virtualization flag. VMs will not use KVM."
    fi
    if systemctl cat libvirtd.service >/dev/null 2>&1; then
        sudo systemctl enable --now libvirtd || warn "libvirtd did not start"
    fi
    if sudo virsh net-info default >/dev/null 2>&1; then
        sudo virsh net-autostart default >/dev/null 2>&1 || true
        sudo virsh net-start default >/dev/null 2>&1 || true
    fi
}

# Proton Pass and Proton Authenticator are not in Debian. Proton publishes
# a version list with a sha512 for each stable amd64 deb.
install_proton_deb() {
    local label="$1" pkg="$2" json_url="$3"
    local arch
    arch="$(dpkg --print-architecture)"
    if [[ $arch != amd64 ]]; then
        warn "$label is published as an amd64 deb. This machine is $arch, skipped."
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install the latest stable $label ($pkg) from Proton"
        return 0
    fi

    local meta parsed version url sum installed
    meta="$(mktemp)"
    if ! curl -fsSL "$json_url" -o "$meta"; then
        warn "Could not read the $label version list. Skipped."
        rm -f "$meta"
        return 0
    fi
    if ! parsed="$(python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))
for rel in data.get("Releases", []):
    if rel.get("CategoryName") != "Stable":
        continue
    raw = rel.get("RolloutPercentage")
    if raw is None:
        raw = rel.get("RolloutProportion")
    if raw is None:
        rollout = 1.0
    else:
        try:
            rollout = float(raw)
        except (TypeError, ValueError):
            rollout = 0
    if rollout < 1:
        continue
    for item in rel.get("File", []):
        url = item.get("Url") or ""
        ident = item.get("Identifier") or ""
        if url.endswith(".deb") or "deb" in ident.lower():
            print(rel.get("Version") or "")
            print(url)
            print(item.get("Sha512CheckSum") or "")
            sys.exit(0)
sys.exit(2)
' "$meta")"; then
        warn "No stable $label deb in the version list. Skipped."
        rm -f "$meta"
        return 0
    fi
    rm -f "$meta"
    version="$(sed -n '1p' <<<"$parsed")"
    url="$(sed -n '2p' <<<"$parsed")"
    sum="$(sed -n '3p' <<<"$parsed")"
    if [[ -z $version || -z $url || -z $sum ]]; then
        warn "$label version list was incomplete. Skipped."
        return 0
    fi
    installed="$(dpkg-query -W -f '${Version}' "$pkg" 2>/dev/null || true)"
    if [[ -n $installed ]] && dpkg --compare-versions "$installed" ge "$version"; then
        log "$label $installed is already installed"
        return 0
    fi

    local dir deb
    dir="$(mktemp -d)"
    deb="$dir/${pkg}.deb"
    log "Downloading $label $version"
    if ! curl -fL --retry 3 -o "$deb" "$url"; then
        warn "Download of $label failed. Skipped."
        rm -rf "$dir"
        return 0
    fi
    if ! (cd "$dir" && echo "${sum}  $(basename "$deb")" | sha512sum --check -); then
        warn "$label checksum did not match. The deb was not installed."
        rm -rf "$dir"
        return 0
    fi
    sudo dpkg -i "$deb" || sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y
    rm -rf "$dir"
}

install_proton_apps() {
    install_proton_deb "Proton Pass" proton-pass \
        "https://proton.me/download/PassDesktop/linux/x64/version.json"
    install_proton_deb "Proton Authenticator" proton-authenticator \
        "https://proton.me/download/authenticator/linux/version.json"
    install_proton_deb "Proton Mail" proton-mail \
        "https://proton.me/download/mail/linux/version.json"
    install_proton_deb "Proton Meet" proton-meet \
        "https://proton.me/download/meet/linux/version.json"
}

# A fresh Debian cloud image has no gpg. The signed repos are added before
# the package lists, so gnupg has to be installed on its own first.
ensure_gpg() {
    if command -v gpg >/dev/null; then
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install gnupg before adding apt repos"
        return 0
    fi
    log "Installing gnupg so signing keys can be checked"
    sudo DEBIAN_FRONTEND=noninteractive apt-get update
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y gnupg
}

# True when the downloaded key file contains this fingerprint.
key_has_fingerprint() {
    local file="$1" want="$2"
    gpg --show-keys --with-colons "$file" 2>/dev/null \
        | awk -F: '/^fpr:/{print $10}' | grep -qx "$want"
}

# Download a signing key and keep it only when the expected fingerprint is present.
install_signing_key() {
    local url="$1" dest="$2" fingerprint="$3" tmp
    tmp="$(mktemp)"
    if ! curl -fsSL "$url" -o "$tmp"; then
        rm -f "$tmp"
        return 1
    fi
    if ! gpg --show-keys "$tmp" >/dev/null 2>&1; then
        if ! gpg --dearmor < "$tmp" > "${tmp}.gpg"; then
            rm -f "$tmp" "${tmp}.gpg"
            return 1
        fi
        mv "${tmp}.gpg" "$tmp"
    fi
    if ! key_has_fingerprint "$tmp" "$fingerprint"; then
        rm -f "$tmp"
        return 1
    fi
    if [[ $dest == *.gpg ]] && grep -q 'BEGIN PGP' "$tmp"; then
        if ! gpg --dearmor < "$tmp" > "${tmp}.gpg"; then
            rm -f "$tmp" "${tmp}.gpg"
            return 1
        fi
        mv "${tmp}.gpg" "$tmp"
    fi
    sudo mkdir -p "$(dirname "$dest")"
    sudo cp "$tmp" "$dest"
    sudo chmod 644 "$dest"
    rm -f "$tmp"
}

# Skip the repo when this script, or the package itself, already configured it.
add_signed_list() {
    local label="$1" list="$2" line="$3" key_url="$4" key_dest="$5" fingerprint="$6"
    local stem
    stem="$(basename "$list")"
    stem="${stem%.list}"
    if compgen -G "/etc/apt/sources.list.d/${stem}*" >/dev/null; then
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: add the $label apt repo"
        return 0
    fi
    log "Adding the $label apt repo"
    if ! install_signing_key "$key_url" "$key_dest" "$fingerprint"; then
        warn "$label apt repo was not added. The signing key did not match."
        return 0
    fi
    printf '%s\n' "$line" | sudo tee "$list" >/dev/null
}

add_opentofu_repo() {
    local providers repo
    if compgen -G '/etc/apt/sources.list.d/opentofu*' >/dev/null; then
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: add the OpenTofu apt repo"
        return 0
    fi
    log "Adding the OpenTofu apt repo"
    providers="$(mktemp)"
    repo="$(mktemp)"
    if ! curl -fsSL https://get.opentofu.org/opentofu.gpg -o "$providers" \
        || ! curl -fsSL https://packages.opentofu.org/opentofu/tofu/gpgkey | gpg --dearmor > "$repo" \
        || ! key_has_fingerprint "$providers" E3E6E43D84CB852EADB0051D0C0AF313E5FD9F80 \
        || ! key_has_fingerprint "$repo" F4AF70F66EAC4337EEECC97407D3DFCD4C61499F; then
        warn "OpenTofu apt repo was not added. A signing key did not match."
        rm -f "$providers" "$repo"
        return 0
    fi
    sudo mkdir -p /etc/apt/keyrings
    sudo cp "$providers" /etc/apt/keyrings/opentofu.gpg
    sudo cp "$repo" /etc/apt/keyrings/opentofu-repo.gpg
    sudo chmod 644 /etc/apt/keyrings/opentofu.gpg /etc/apt/keyrings/opentofu-repo.gpg
    rm -f "$providers" "$repo"
    sudo tee /etc/apt/sources.list.d/opentofu.list >/dev/null <<'EOF'
deb [signed-by=/etc/apt/keyrings/opentofu.gpg,/etc/apt/keyrings/opentofu-repo.gpg] https://packages.opentofu.org/opentofu/tofu/any/ any main
EOF
}

# HashiCorp publishes bookworm and trixie, not the current testing codename.
add_hashicorp_repo() {
    local suite
    if compgen -G '/etc/apt/sources.list.d/hashicorp*' >/dev/null; then
        return 0
    fi
    suite="$(. /etc/os-release && printf '%s' "${VERSION_CODENAME:-}")"
    case "$suite" in
        bookworm|trixie) ;;
        *) suite=trixie ;;
    esac
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: add the HashiCorp apt repo ($suite) for terraform"
        return 0
    fi
    log "Adding the HashiCorp apt repo ($suite)"
    if ! install_signing_key https://apt.releases.hashicorp.com/gpg \
        /usr/share/keyrings/hashicorp-archive-keyring.gpg \
        D55C0D1AC78A8D8126CB631CFC9CA96ACA026560; then
        warn "HashiCorp apt repo was not added. The signing key did not match."
        return 0
    fi
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com ${suite} main" \
        | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
}

# Brave and Spotify publish signed apt repos. Keybase's repo is not enabled:
# on this laptop it was turned off, and a broken repo would stop apt update.
enable_apt_repos() {
    local arch
    arch="$(dpkg --print-architecture)"
    if ! compgen -G '/etc/apt/sources.list.d/brave-browser*' >/dev/null; then
        if [[ $DRY -eq 1 ]]; then
            echo "dry-run: add the Brave apt repo"
        else
            log "Adding the Brave apt repo"
            sudo curl -fsSL -o /usr/share/keyrings/brave-browser-archive-keyring.gpg \
                https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
            echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/brave-browser-archive-keyring.gpg] https://brave-browser-apt-release.s3.brave.com stable main" \
                | sudo tee /etc/apt/sources.list.d/brave-browser-release.list >/dev/null
        fi
    fi
    # Spotify rotated this key in 2026. Refresh the file this script writes.
    # Leave a Spotify source that came from somewhere else alone.
    local spotify_list=/etc/apt/sources.list.d/spotify.list
    local spotify_key=/etc/apt/keyrings/spotify.gpg
    local manage_spotify=0
    if [[ $arch == amd64 ]]; then
        if [[ -f $spotify_list ]] && grep -q 'signed-by=/etc/apt/keyrings/spotify.gpg' "$spotify_list"; then
            manage_spotify=1
        elif ! compgen -G '/etc/apt/sources.list.d/spotify*' >/dev/null; then
            manage_spotify=1
        fi
    fi
    if [[ $manage_spotify -eq 1 ]]; then
        if [[ $DRY -eq 1 ]]; then
            echo "dry-run: add the Spotify apt repo"
        else
            log "Adding the Spotify apt repo"
            sudo mkdir -p /etc/apt/keyrings
            sudo curl -fsSL -o "$spotify_key" \
                https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.gpg
            echo "deb [arch=amd64 signed-by=${spotify_key}] https://repository.spotify.com stable non-free" \
                | sudo tee "$spotify_list" >/dev/null
        fi
    fi
    add_signed_list "Claude Code" /etc/apt/sources.list.d/claude-code.list \
        "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main" \
        https://downloads.claude.ai/keys/claude-code.asc \
        /etc/apt/keyrings/claude-code.asc \
        31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
    add_signed_list "Grok Bot" /etc/apt/sources.list.d/grok-bot.list \
        "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/grok-bot.gpg] https://downloads.cursor.com/aptrepo grok-bot main" \
        https://downloads.cursor.com/keys/anysphere.asc \
        /usr/share/keyrings/grok-bot.gpg \
        380FF4BCDC34A4BD92A3565342A1772E62E492D6
    add_signed_list "GitHub CLI" /etc/apt/sources.list.d/github-cli.list \
        "deb [arch=${arch} signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        /etc/apt/keyrings/githubcli-archive-keyring.gpg \
        7F38BBB59D064DBCB3D84D725612B36462313325
    add_opentofu_repo
    add_hashicorp_repo
}

pkg_version() {
    dpkg-query -W -f '${Version}' "$1" 2>/dev/null || true
}

install_local_deb() {
    local deb="$1"
    sudo apt-get install -y "$deb" || sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y
}

# Latest GitHub release asset. prefix selects one deb when a release has several
# (yaak_ rather than yaak-cef_, bit-Bitwarden- rather than the OSS build).
install_github_deb() {
    local label="$1" pkg="$2" api="$3" prefix="$4"
    local arch parsed version url digest installed dir deb
    arch="$(dpkg --print-architecture)"
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install the latest $label ($pkg) for $arch from GitHub"
        return 0
    fi
    if ! parsed="$(curl -fsSL -H "Accept: application/vnd.github+json" -H "User-Agent: debian-desktop-install" "$api" | python3 -c '
import json, sys
data = json.load(sys.stdin)
rels = data if isinstance(data, list) else [data]
arch = sys.argv[1]
prefix = sys.argv[2]
for rel in rels:
    for asset in rel.get("assets") or []:
        name = asset.get("name") or ""
        if not name.endswith(".deb"):
            continue
        if prefix and not name.startswith(prefix):
            continue
        if arch not in name:
            continue
        tag = rel.get("tag_name") or ""
        for lead in ("desktop-v", "v"):
            if tag.startswith(lead):
                tag = tag[len(lead):]
                break
        print(tag)
        print(asset.get("browser_download_url") or "")
        print(asset.get("digest") or "")
        sys.exit(0)
sys.exit(2)
' "$arch" "$prefix")"; then
        warn "No $label deb for $arch. Skipped."
        return 0
    fi
    version="$(sed -n '1p' <<<"$parsed")"
    url="$(sed -n '2p' <<<"$parsed")"
    digest="$(sed -n '3p' <<<"$parsed")"
    installed="$(pkg_version "$pkg")"
    if [[ -n $installed && -n $version ]] && dpkg --compare-versions "$installed" ge "$version"; then
        log "$label $installed is already installed"
        return 0
    fi
    dir="$(mktemp -d)"
    deb="$dir/${pkg}.deb"
    log "Downloading $label ${version:-latest}"
    if ! curl -fL --retry 3 -o "$deb" "$url"; then
        warn "Download of $label failed. Skipped."
        rm -rf "$dir"
        return 0
    fi
    if [[ $digest == sha256:* ]]; then
        if ! (cd "$dir" && echo "${digest#sha256:}  $(basename "$deb")" | sha256sum --check -); then
            warn "$label checksum did not match. The deb was not installed."
            rm -rf "$dir"
            return 0
        fi
    fi
    install_local_deb "$deb" || warn "$label did not install."
    rm -rf "$dir"
}

install_slack() {
    local arch url version installed dir deb
    arch="$(dpkg --print-architecture)"
    if [[ $arch != amd64 ]]; then
        warn "Slack's deb is amd64-only. This machine is $arch, skipped."
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install the current Slack deb linked from slack.com"
        return 0
    fi
    url="$(curl -fsSL "https://slack.com/downloads/instructions/linux?build=deb" | python3 -c '
import sys, re
urls = re.findall(r"https://downloads\.slack-edge\.com/desktop-releases/linux/x64/[0-9.]+/slack-desktop-[0-9.]+-amd64\.deb", sys.stdin.read())
print(urls[0] if urls else "")
')"
    if [[ -z $url ]]; then
        warn "Could not find the current Slack deb. Skipped."
        return 0
    fi
    version="$(sed -n 's/.*slack-desktop-\([0-9.]*\)-amd64.deb/\1/p' <<<"$url")"
    installed="$(pkg_version slack-desktop)"
    if [[ -n $installed && -n $version ]] && dpkg --compare-versions "$installed" ge "$version"; then
        log "Slack $installed is already installed"
        return 0
    fi
    dir="$(mktemp -d)"
    deb="$dir/slack-desktop.deb"
    log "Downloading Slack ${version:-latest}"
    if ! curl -fL --retry 3 -o "$deb" "$url"; then
        warn "Download of Slack failed. Skipped."
        rm -rf "$dir"
        return 0
    fi
    install_local_deb "$deb" || warn "Slack did not install."
    rm -rf "$dir"
}

install_keybase() {
    local arch dir deb
    arch="$(dpkg --print-architecture)"
    if [[ $arch != amd64 ]]; then
        warn "Keybase's deb is amd64-only. This machine is $arch, skipped."
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install Keybase from prerelease.keybase.io without enabling its apt repo"
        return 0
    fi
    if [[ -n $(pkg_version keybase) ]]; then
        log "Keybase $(pkg_version keybase) is already installed"
        return 0
    fi
    # This file tells the Keybase package not to add its apt repo. That repo
    # was disabled on this laptop because it breaks apt update.
    sudo mkdir -p /etc/default
    sudo touch /etc/default/keybase
    dir="$(mktemp -d)"
    deb="$dir/keybase_amd64.deb"
    log "Downloading Keybase"
    if ! curl -fL --retry 3 -o "$deb" https://prerelease.keybase.io/keybase_amd64.deb; then
        warn "Download of Keybase failed. Skipped."
        rm -rf "$dir"
        return 0
    fi
    install_local_deb "$deb" || warn "Keybase did not install."
    rm -rf "$dir"
}

install_zoom() {
    local arch dir deb
    arch="$(dpkg --print-architecture)"
    if [[ $arch != amd64 ]]; then
        warn "Zoom's deb is amd64-only. This machine is $arch, skipped."
        return 0
    fi
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install Zoom from zoom.us/client/latest"
        return 0
    fi
    if [[ -n $(pkg_version zoom) ]]; then
        log "Zoom $(pkg_version zoom) is already installed"
        return 0
    fi
    dir="$(mktemp -d)"
    deb="$dir/zoom_amd64.deb"
    log "Downloading Zoom"
    if ! curl -fL --retry 3 -o "$deb" https://zoom.us/client/latest/zoom_amd64.deb; then
        warn "Download of Zoom failed. Skipped."
        rm -rf "$dir"
        return 0
    fi
    install_local_deb "$deb" || warn "Zoom did not install."
    rm -rf "$dir"
}

install_extra_apps() {
    install_github_deb "Yaak" yaak \
        "https://api.github.com/repos/mountain-loop/yaak/releases/latest" "yaak_"
    install_github_deb "Bitwarden" bitwarden \
        "https://api.github.com/repos/bitwarden/clients/releases?per_page=15" "bit-Bitwarden-"
    install_slack
    install_keybase
    install_zoom
    install_github_deb "UpCloud CLI" upcloud-cli \
        "https://api.github.com/repos/UpCloudLtd/upcloud-cli/releases/latest" "upcloud-cli_"
    install_github_deb "OpenBao" openbao \
        "https://api.github.com/repos/openbao/openbao/releases/latest" "openbao_"
}

# Grok Build has no apt package. Claude Code and Grok Bot come from apt.
# No account data is copied. The first launch of each command signs in.
install_user_cli() {
    local name="$1" url="$2" script
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: install $name from $url"
        return 0
    fi
    script="$(mktemp)"
    if ! curl -fsSL "$url" -o "$script"; then
        warn "$name was not downloaded"
        rm -f "$script"
        return 0
    fi
    log "Installing $name"
    bash "$script" || warn "$name did not install. Run it again when the network is up."
    rm -f "$script"
}

install_coding_agents() {
    mkdir -p "$HOME/.local/bin"
    export PATH="$HOME/.local/bin:$HOME/.grok/bin:${PATH:-}"
    # A second run must not download Grok again. That installer rewrites
    # ~/.grok/config.toml and the login shell's rc. Memory, skills, and
    # sessions live under ~/.grok and are left untouched either way.
    if [[ -x $HOME/.grok/bin/grok || -x $HOME/.local/bin/grok ]]; then
        log "Grok Build is already installed. Leaving ~/.grok and the shell rc alone."
        return 0
    fi
    install_user_cli "Grok Build" "https://x.ai/cli/install.sh"
}

# Adds git aliases without replacing an existing ~/.gitconfig. That file
# holds the name, email, and credential helper, and those stay put.
install_workflow() {
    install_file "$ROOT/dotfiles/aliases" "$HOME/.config/shell/aliases"
    install_file "$ROOT/dotfiles/nanorc" "$HOME/.nanorc"
    install_file "$ROOT/dotfiles/gitconfig" "$HOME/.config/git/workflow.conf"
    local include_line='path = ~/.config/git/workflow.conf'
    if [[ $DRY -eq 1 ]]; then
        if [[ -f $HOME/.gitconfig ]] && ! grep -q 'git/workflow.conf' "$HOME/.gitconfig"; then
            echo "dry-run: append workflow include to $HOME/.gitconfig (old file is renamed first)"
        elif [[ ! -f $HOME/.gitconfig ]]; then
            echo "dry-run: create $HOME/.gitconfig with the workflow include"
        fi
        return 0
    fi
    if [[ ! -f $HOME/.gitconfig ]]; then
        cat > "$HOME/.gitconfig" <<'EOF'
[user]
	name = davidestf
	email = davide@protoweb.me
[include]
	path = ~/.config/git/workflow.conf
EOF
        return 0
    fi
    if grep -q 'git/workflow.conf' "$HOME/.gitconfig"; then
        return 0
    fi
    local bak="${HOME}/.gitconfig.bak.$(date +%Y%m%d%H%M%S)"
    log "Keeping the old copy at $bak"
    cp -a "$HOME/.gitconfig" "$bak"
    printf '\n[include]\n\tpath = ~/.config/git/workflow.conf\n' >> "$HOME/.gitconfig"
}

# A reinstall renames ~/.zshrc and copies the repo file over it. Stop if the
# live file still holds API passwords, so they are not left only in a backup.
protect_shell_secrets() {
    [[ -f $HOME/.zshrc ]] || return 0
    if grep -qE '^(export[[:space:]]+)?(UPCLOUD_PASSWORD|PKR_VAR_UPCLOUD_PASSWORD)=' "$HOME/.zshrc"; then
        echo "Refusing to continue. ~/.zshrc still contains UpCloud passwords." >&2
        echo "Move them to ~/.config/private/env and delete those lines." >&2
        echo "The example is dotfiles/private-env.example. The directory must be mode 700." >&2
        exit 1
    fi
}

install_shell_and_editors() {
    local custom
    protect_shell_secrets
    if [[ ! -d $HOME/.oh-my-zsh ]]; then
        log "Installing Oh My Zsh"
        run git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
    fi
    custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
    if [[ ! -d $custom/plugins/zsh-autosuggestions ]]; then
        log "Installing zsh-autosuggestions"
        run git clone --depth 1 https://github.com/zsh-users/zsh-autosuggestions \
            "$custom/plugins/zsh-autosuggestions"
    fi
    install_file "$ROOT/dotfiles/zshrc" "$HOME/.zshrc"
    install_file "$ROOT/dotfiles/vimrc" "$HOME/.vimrc"
    install_file "$ROOT/dotfiles/tmux.conf" "$HOME/.tmux.conf"
    install_tree "$ROOT/dotfiles/nvim" "$HOME/.config/nvim"
    install_file "$ROOT/config/terminator/config" "$HOME/.config/terminator/config"
    install_file "$ROOT/config/kitty/kitty.conf" "$HOME/.config/kitty/kitty.conf"
    install_workflow

    if [[ $DRY -eq 1 ]]; then
        return 0
    fi
    if [[ ! -d $HOME/.vim/bundle/Vundle.vim ]]; then
        git clone --depth 1 https://github.com/VundleVim/Vundle.vim.git \
            "$HOME/.vim/bundle/Vundle.vim"
    fi
    mkdir -p "$HOME/.cache"
    log "Installing Vim plugins"
    # nomore: a missing colorscheme must not sit on "Press ENTER" and skip PluginInstall.
    vim --not-a-term -u "$HOME/.vimrc" '+set nomore' +PluginInstall +qa </dev/null \
        >"$HOME/.cache/vim-plugin-install.log" 2>&1 || \
        warn "Vim plugins were not installed. Open vim and run :PluginInstall. Log: ~/.cache/vim-plugin-install.log"
    if command -v nvim >/dev/null; then
        log "Installing Neovim plugins. This can take a few minutes."
        timeout 300 nvim --headless '+Lazy! sync' +qa </dev/null \
            >"$HOME/.cache/nvim-plugin-install.log" 2>&1 || \
            warn "Neovim plugins were not finished. Open nvim once and let Lazy finish. Log: ~/.cache/nvim-plugin-install.log"
    fi
    if [[ $LOGIN_SHELL == zsh ]]; then
        sudo chsh -s "$(command -v zsh)" "$USER"
        log "Login shell is now zsh. It applies at the next login."
    fi
}

# Nordic is the GTK theme on this laptop: ~/.themes/Nordic. It is not a
# Debian package, so it does not appear in /usr/share/themes. A copy also
# goes to /usr/share/themes so the login screen can read it.
install_gtk_theme() {
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: Nordic theme and Nordzy icons"
        return 0
    fi
    mkdir -p "$HOME/.themes" "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0" "$HOME/.local/share/icons"
    if [[ ! -d $HOME/.themes/Nordic || ! -d /usr/share/themes/Nordic ]]; then
        local tmp
        tmp="$(mktemp -d)"
        if git clone --depth 1 https://github.com/EliverLara/Nordic.git "$tmp/Nordic"; then
            if [[ ! -d $HOME/.themes/Nordic ]]; then
                cp -a "$tmp/Nordic" "$HOME/.themes/Nordic"
            fi
            if [[ ! -d /usr/share/themes/Nordic ]]; then
                sudo cp -a "$tmp/Nordic" /usr/share/themes/Nordic
            fi
        else
            warn "Nordic theme was not downloaded"
        fi
        rm -rf "$tmp"
    fi
    if [[ ! -d $HOME/.local/share/icons/Nordzy ]] && [[ ! -d $HOME/.icons/Nordzy ]]; then
        local tmp
        tmp="$(mktemp -d)"
        if git clone --depth 1 https://github.com/alvatip/Nordzy-icon.git "$tmp/Nordzy-icon"; then
            (cd "$tmp/Nordzy-icon" && ./install.sh -t default -c dark) || \
                warn "Nordzy icons were not installed"
        else
            warn "Nordzy icons were not downloaded"
        fi
        rm -rf "$tmp"
    fi
    # The greeter runs as its own user and cannot read an icon theme in $HOME.
    if [[ -d $HOME/.local/share/icons/Nordzy && ! -d /usr/share/icons/Nordzy ]]; then
        sudo cp -a "$HOME/.local/share/icons/Nordzy" /usr/share/icons/Nordzy
        sudo gtk-update-icon-cache -f /usr/share/icons/Nordzy >/dev/null 2>&1 || true
    fi
    cat > "$HOME/.config/gtk-3.0/settings.ini" <<'EOF'
[Settings]
gtk-theme-name=Nordic
gtk-icon-theme-name=Nordzy-dark
gtk-font-name=Sans 10
gtk-application-prefer-dark-theme=1
EOF
    # Nautilus is libadwaita. A GTK theme name here makes it draw broken
    # controls. Dark mode alone is what that app can follow.
    cat > "$HOME/.config/gtk-4.0/settings.ini" <<'EOF'
[Settings]
gtk-icon-theme-name=Nordzy-dark
gtk-font-name=Sans 10
gtk-application-prefer-dark-theme=1
EOF
}

install_sway_files() {
    install_tree "$ROOT/sway-config/sway" "$HOME/.config/sway"
    install_tree "$ROOT/sway-config/waybar" "$HOME/.config/waybar"
    install_tree "$ROOT/sway-config/wofi" "$HOME/.config/wofi"
    install_tree "$ROOT/sway-config/swaync" "$HOME/.config/swaync"
    install_tree "$ROOT/sway-config/gammastep" "$HOME/.config/gammastep"
    install_file "$ROOT/config/rofi/nord.rasi" "$HOME/.config/rofi/nord.rasi"
    install_file "$ROOT/config/mimeapps.list" "$HOME/.config/mimeapps.list"

    if [[ -f $HOST_DIR/outputs.conf ]]; then
        install_file "$HOST_DIR/outputs.conf" "$HOME/.config/sway/config.d/10-outputs.conf"
    fi
    if [[ -f $HOST_DIR/input.conf ]]; then
        install_file "$HOST_DIR/input.conf" "$HOME/.config/sway/config.d/20-input.conf"
    fi
    if [[ -f $HOST_DIR/waybar.config ]]; then
        install_file "$HOST_DIR/waybar.config" "$HOME/.config/waybar/config"
    fi
    if [[ -f $HOST_DIR/gammastep.ini ]]; then
        install_file "$HOST_DIR/gammastep.ini" "$HOME/.config/gammastep/config.ini"
    fi
    if [[ -f $HOST_DIR/autostart.cmds ]]; then
        install_file "$HOST_DIR/autostart.cmds" "$HOME/.config/sway/config.d/autostart.cmds"
    fi

    if [[ $DRY -eq 0 ]]; then
        chmod +x "$HOME/.config/sway/bin/"*.sh "$HOME/.config/waybar/bin/"*.sh 2>/dev/null || true
        # Sway starts Waybar with `swaybar_command waybar`. Debian's user
        # service starts a second one, so the session shows two bars.
        sudo systemctl --global disable waybar.service 2>/dev/null || true
        systemctl --user mask --now waybar.service 2>/dev/null || true
        mkdir -p "$HOME/Pictures/screenshots" \
            "$HOME/.config/xdg-desktop-portal" \
            "$HOME/.config/environment.d"
        cat > "$HOME/.config/xdg-desktop-portal/portals.conf" <<'EOF'
[preferred]
default=gtk
org.freedesktop.impl.portal.Screencast=wlr
org.freedesktop.impl.portal.Screenshot=wlr
org.freedesktop.impl.portal.Inhibit=none
EOF
        mkdir -p "$HOME/.config/xdg-desktop-portal-wlr"
        cat > "$HOME/.config/xdg-desktop-portal-wlr/config" <<'EOF'
[screencast]
max_fps=30
chooser_type=simple
chooser_cmd=slurp -f %o -or
EOF
        cat > "$HOME/.config/environment.d/sway.conf" <<'EOF'
MOZ_ENABLE_WAYLAND=1
EOF
        if ! compgen -G '/sys/class/power_supply/BAT*' >/dev/null; then
            sed -i 's/"battery", //' "$HOME/.config/waybar/config"
        fi
    else
        echo "dry-run: write portals.conf and sway environment"
    fi
    install_gtk_theme
}

install_i3_files() {
    install_tree "$ROOT/config/i3" "$HOME/.config/i3"
    install_tree "$ROOT/config/polybar" "$HOME/.config/polybar"
    install_tree "$ROOT/config/picom" "$HOME/.config/picom"
    install_tree "$ROOT/config/alacritty" "$HOME/.config/alacritty"
    install_tree "$ROOT/config/rofi" "$HOME/.config/rofi"
    install_tree "$ROOT/config/compton" "$HOME/.config/compton"
    install_file "$ROOT/config/terminator/config" "$HOME/.config/terminator/config"
    install_file "$ROOT/config/dunst/dunstrc" "$HOME/.config/dunst/dunstrc"
    install_file "$ROOT/config/mimeapps.list" "$HOME/.config/mimeapps.list"
    if [[ -f $ROOT/config/.dotfiles/.Xresources ]]; then
        install_file "$ROOT/config/.dotfiles/.Xresources" "$HOME/.Xresources"
    fi
    if [[ -f $HOST_DIR/i3-screens.sh ]]; then
        install_file "$HOST_DIR/i3-screens.sh" "$HOME/.config/i3/bin/screen_setup.sh"
    fi
    install_gtk_theme
    if [[ $DRY -eq 1 ]]; then
        echo "dry-run: polybar battery, script permissions"
        return 0
    fi
    chmod +x "$HOME/.config/i3/bin/"* "$HOME/.config/polybar/launch.sh" \
        "$HOME/.config/polybar/scripts/"* 2>/dev/null || true
    mkdir -p "$HOME/Pictures/screenshots"
    local bat cfg
    cfg="$HOME/.config/polybar/config.ini"
    if [[ -f $cfg ]] && ! compgen -G '/sys/class/power_supply/BAT*' >/dev/null; then
        sed -i 's/ battery / /' "$cfg"
    elif [[ -f $cfg ]]; then
        bat="$(basename "$(echo /sys/class/power_supply/BAT*)")"
        sed -i "s/^battery = .*/battery = ${bat}/" "$cfg"
    fi
}

capture_outputs() {
    if [[ -z ${SWAYSOCK:-} ]]; then
        echo "Run --capture from inside a Sway session."
        exit 1
    fi
    local body dest
    body="$(swaymsg -t get_outputs | python3 -c '
import json, sys
data = json.load(sys.stdin)
found = False
for output in data:
    if not output.get("active"):
        continue
    mode = output.get("current_mode") or {}
    rect = output.get("rect") or {}
    width, height = mode.get("width"), mode.get("height")
    if not width or not height:
        continue
    found = True
    scale = output.get("scale", 1)
    print("output %s {" % output["name"])
    print("    scale %s" % scale)
    print("    resolution %sx%s" % (width, height))
    print("    position %s,%s" % (rect.get("x", 0), rect.get("y", 0)))
    print("}")
    print()
if not found:
    sys.exit(2)
')" || { echo "No active screens reported by Sway."; exit 1; }

    # Do not replace a hand-written layout. A dock that is unplugged today
    # would otherwise disappear from the profile.
    if [[ -f $HOST_DIR/outputs.conf ]]; then
        dest="$HOST_DIR/outputs.captured.conf"
        log "A layout already exists. Writing the live screens to $dest"
    else
        dest="$HOST_DIR/outputs.conf"
        log "Saving the current screens to $dest"
    fi
    if [[ $DRY -eq 1 ]]; then
        printf '%s\n' "$body"
        return 0
    fi
    mkdir -p "$HOST_DIR"
    {
        echo "# Captured on $HOST at $(date -Iseconds)."
        echo "# Copy the blocks you want into outputs.conf, then run ./install.sh again."
        echo
        printf '%s\n' "$body"
    } > "$dest"
    if [[ ! -f $HOST_DIR/wm ]]; then
        echo sway > "$HOST_DIR/wm"
    fi
    log "Review $dest before reloading Sway."
}

if [[ $CAPTURE -eq 1 ]]; then
    capture_outputs
    exit 0
fi

protect_shell_secrets
log "Computer: $HOST"
log "Session:  $WM"
if [[ -d $HOST_DIR ]]; then
    log "Profile:  $HOST_DIR"
else
    log "Profile:  none yet. Screens stay on their preferred mode."
    log "          After login, run ./install.sh --capture to save them."
fi

ensure_gpg
enable_apt_repos
REPO_ADDED=0
add_vscodium_repo
if [[ $DRY -eq 0 ]]; then
    sudo -v
    sudo apt-get update
fi

lists=("$ROOT/packages/base.txt")
[[ $WM == sway || $WM == both ]] && lists+=("$ROOT/packages/sway.txt")
[[ $WM == i3 || $WM == both ]] && lists+=("$ROOT/packages/i3.txt")
if [[ $DESKTOP_ONLY -eq 0 ]]; then
    lists+=("$ROOT/packages/work.txt")
fi

collect_packages "${lists[@]}"
install_packages "${PKGS[@]}"
# Debian 13 dropped these names. Testing still has the first of each pair.
install_one_of policykit-1-gnome mate-polkit
install_one_of tldr tealdeer
# Debian 13 renamed dnsutils. Testing still ships that older name.
install_one_of bind9-dnsutils dnsutils
install_virt_host
ensure_display_manager
configure_keyboard
install_proton_apps
install_extra_apps

install_shell_and_editors
install_coding_agents
[[ $WM == sway || $WM == both ]] && install_sway_files
[[ $WM == i3 || $WM == both ]] && install_i3_files
enable_pipewire
configure_sleep

if [[ $DRY -eq 0 ]]; then
    groups_to_add=(video plugdev)
    extra_group=""
    for extra_group in docker libvirt kvm render; do
        if getent group "$extra_group" >/dev/null; then
            groups_to_add+=("$extra_group")
        fi
    done
    sudo usermod -aG "$(IFS=,; echo "${groups_to_add[*]}")" "$USER" || true
fi

session_label="$WM"
[[ $WM == both ]] && session_label="Sway or i3"
cat <<EOF

Done.
  Log out and choose ${session_label} in the login screen.
  Super+Return opens Terminator. Super+D opens the app launcher.
  claude and grok are on PATH. Each one asks you to sign in the first time.
  Secrets go in ~/.config/private/env (see dotfiles/private-env.example).
  Log out once before using virsh. The libvirt and kvm groups apply at the next login.
  A new computer's screens: log in, then ./install.sh --capture
EOF
