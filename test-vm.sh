#!/usr/bin/env bash
# Install this repo into a throwaway Debian VM, then throw the VM away.
# The guest does not change your real home. The disk stays in ~/.cache.
# libvirt-qemu gets execute-only access on $HOME so it can open that disk.
#
#   ./test-vm.sh              # desktop, shell, kitty, nano, git. Skips the work tools.
#   ./test-vm.sh --full       # the same install a fresh PC would get
#   ./test-vm.sh --destroy    # delete the test VM and its disk
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Debian's default is qemu:///session, which has no "default" NAT network.
export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
NAME="debian-desktop-test"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/i3-sway-config"
BASE_URL="https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2"
BASE="$CACHE/debian-13-generic-amd64.qcow2"
DISK="$CACHE/${NAME}.qcow2"
KEY="$CACHE/id_ed25519"
USER_DATA="$CACHE/user-data.yaml"
MODE="desktop-only"

usage() {
    cat <<'EOF'
Usage: ./test-vm.sh [--full | --destroy]

Creates a Debian 13 VM with virsh, copies this repo into it, and runs
./install.sh there. Your real home directory is not modified.

The first run needs KVM and the system libvirt daemon:
  sudo apt install qemu-system-x86 libvirt-daemon-system libvirt-clients virtinst cloud-image-utils ovmf
  sudo modprobe kvm_amd          # kvm_intel on an Intel CPU
  sudo virsh net-start default
  sudo usermod -aG libvirt,kvm "$USER"
Then log out and back in so the group applies.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --full) MODE="full" ;;
        --destroy)
            virsh destroy "$NAME" 2>/dev/null || true
            virsh undefine "$NAME" --nvram --remove-all-storage 2>/dev/null \
                || virsh undefine "$NAME" --remove-all-storage 2>/dev/null || true
            rm -f "$DISK" "$CACHE/seed.iso"
            if command -v setfacl >/dev/null; then
                setfacl -x u:libvirt-qemu "$HOME" "$(dirname "$CACHE")" "$CACHE" 2>/dev/null || true
            fi
            echo "Removed VM $NAME"
            exit 0
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1"; usage; exit 2 ;;
    esac
    shift
done

missing=()
for cmd in virsh virt-install qemu-img cloud-localds ssh rsync; do
    command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing: ${missing[*]}"
    echo
    usage
    exit 1
fi
if [[ ! -e /dev/kvm ]]; then
    echo "KVM is not loaded (/dev/kvm is missing)."
    if grep -q svm /proc/cpuinfo; then
        echo "  sudo modprobe kvm_amd"
        echo "  echo kvm_amd | sudo tee /etc/modules-load.d/kvm.conf"
    elif grep -q vmx /proc/cpuinfo; then
        echo "  sudo modprobe kvm_intel"
        echo "  echo kvm_intel | sudo tee /etc/modules-load.d/kvm.conf"
    else
        echo "This CPU has no svm or vmx flag, so the test needs another machine."
    fi
    exit 1
fi

mkdir -p "$CACHE"
if [[ ! -f $BASE ]]; then
    echo "Downloading the Debian 13 cloud image (once) to $BASE"
    curl -fL --retry 3 -o "$BASE.partial" "$BASE_URL"
    mv "$BASE.partial" "$BASE"
fi
if [[ ! -f $KEY ]]; then
    ssh-keygen -t ed25519 -N "" -f "$KEY" -C "debian-desktop-test" >/dev/null
fi

if virsh dominfo "$NAME" >/dev/null 2>&1; then
    echo "VM $NAME already exists. Run ./test-vm.sh --destroy first."
    exit 1
fi

if ! LC_ALL=C virsh net-list --name | grep -qx default; then
    net_out="$(LC_ALL=C virsh net-start default 2>&1)" || true
    if [[ $net_out != *"already active"* && $net_out != *"Network default started"* ]]; then
        echo "The default NAT network did not start."
        [[ -n $net_out ]] && echo "$net_out"
        echo "  sudo virsh net-start default"
        echo "  sudo virsh net-autostart default"
        exit 1
    fi
fi

pubkey="$(cat "${KEY}.pub")"
cat > "$USER_DATA" <<EOF
#cloud-config
hostname: desktop-test
users:
  - name: ds
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    lock_passwd: true
    ssh_authorized_keys:
      - ${pubkey}
package_update: true
packages:
  - git
  - ca-certificates
  - rsync
  - sudo
  - openssh-server
EOF
# A previous run may have handed these files to libvirt-qemu. Recreate them as ourselves.
rm -f "$CACHE/seed.iso" "$DISK"
cloud-localds "$CACHE/seed.iso" "$USER_DATA"

# AppArmor only allows the files libvirt lists. A qcow2 backing file is opened
# by QEMU and is not on that list, so the disk has to be a standalone copy.
echo "Copying the Debian image into a standalone disk..."
qemu-img convert -f qcow2 -O qcow2 "$BASE" "$DISK"
qemu-img resize "$DISK" 20G >/dev/null

# Home is mode 700. QEMU runs as libvirt-qemu and must walk to the disk.
# Execute-only does not let it list $HOME.
if ! command -v setfacl >/dev/null; then
    echo "setfacl is missing. Install the acl package so QEMU can reach the disk."
    exit 1
fi
echo "Letting libvirt-qemu follow the path to $CACHE"
setfacl -m u:libvirt-qemu:x "$HOME" "$(dirname "$CACHE")" "$CACHE"
setfacl -m u:libvirt-qemu:r "$DISK" "$CACHE/seed.iso"

virt-install \
    --connect "$LIBVIRT_DEFAULT_URI" \
    --name "$NAME" \
    --memory 4096 \
    --vcpus 2 \
    --disk "path=${DISK},format=qcow2" \
    --disk "path=${CACHE}/seed.iso,device=cdrom" \
    --osinfo debian13 \
    --boot uefi,loader.secure=no \
    --network network=default \
    --graphics vnc,listen=127.0.0.1,port=5900 \
    --video model=virtio,accel3d=no \
    --import \
    --noautoconsole

echo "Waiting for the VM to get an address..."
ip=""
for _ in $(seq 1 60); do
    ip="$(virsh domifaddr "$NAME" 2>/dev/null | awk '/ipv4/ {print $4}' | cut -d/ -f1 | head -1 || true)"
    if [[ -z $ip ]]; then
        ip="$(virsh net-dhcp-leases default 2>/dev/null | awk -v n="$NAME" '$0 ~ n {print $5}' | cut -d/ -f1 | tail -1 || true)"
    fi
    if [[ -n $ip ]]; then
        break
    fi
    sleep 5
done
if [[ -z $ip ]]; then
    echo "The VM started but no address showed up. Check: virsh console $NAME"
    exit 1
fi

ssh_cmd=(ssh -i "$KEY" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5)
echo "Waiting for ssh on $ip..."
ssh_up=0
for _ in $(seq 1 36); do
    if "${ssh_cmd[@]}" "ds@${ip}" true 2>/dev/null; then
        ssh_up=1
        break
    fi
    sleep 5
done
if [[ $ssh_up -eq 0 ]]; then
    echo "SSH did not come up on $ip. Check: virsh console $NAME"
    exit 1
fi

# sshd is up before cloud-init finishes installing rsync.
echo "Waiting for cloud-init to install rsync..."
"${ssh_cmd[@]}" "ds@${ip}" "cloud-init status --wait" || echo "cloud-init reported an error. Checking for rsync anyway."
if ! "${ssh_cmd[@]}" "ds@${ip}" "command -v rsync" >/dev/null; then
    echo "rsync is still missing. Installing it."
    "${ssh_cmd[@]}" "ds@${ip}" "sudo DEBIAN_FRONTEND=noninteractive apt-get update && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y rsync"
fi

rsync -az --delete \
    --exclude .git \
    -e "${ssh_cmd[*]}" \
    "$ROOT/" "ds@${ip}:i3-sway-config/"

install_args=()
[[ $MODE == desktop-only ]] && install_args+=(--desktop-only)
echo "Running ./install.sh ${install_args[*]:-} inside the VM"
"${ssh_cmd[@]}" "ds@${ip}" "cd i3-sway-config && ./install.sh ${install_args[*]:-}"

cat <<EOF

The test VM is $NAME at $ip.
  ssh -i $KEY ds@$ip
  # inside: kitty --version, nano, git lg, ls ~/.config/kitty

When you are finished:
  ./test-vm.sh --destroy
EOF
