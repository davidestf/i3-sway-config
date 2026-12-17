# Debian desktop, one command

After a fresh Debian install this repo puts back the session you already use: Sway or i3, Terminator, Vim, Neovim, tmux, zsh, Claude Code, and Grok Build. The same command works on a laptop and on a home PC. Screen names are not baked into the shared config.

```bash
sudo apt install git ca-certificates
git clone https://github.com/davidestf/i3-sway-config.git
cd i3-sway-config
./install.sh
```

On this laptop the hostname is `eclipse`, so `./install.sh` selects Sway and the dock layout in `machines/eclipse/`. On a computer with no `machines/<hostname>/` directory it still installs Sway, and each monitor uses its preferred mode.

```bash
./install.sh i3          # X11 session instead
./install.sh both        # install both, pick one at the login screen
./install.sh --desktop-only
./install.sh --dm gdm         # default. Debian also installs GNOME Shell
./install.sh --dm lightdm     # LightDM. Does not install GNOME
./install.sh --dry-run
```

Log out, then choose Sway or i3. Super+Return opens Terminator. Super+D opens Rofi.

At login, Terminator opens on workspace 1 with Joplin stacked behind it, Brave opens on workspace 2 with Slack stacked behind it, VSCodium opens on 3, and KeePassXC, Proton Pass, and Proton Authenticator open on 10. Brave is the default browser. Chromium stays installed and opens on workspace 2 when you start it. A program that is not installed is skipped. The session stays on workspace 1.

A new machine gets GDM. Debian installs GNOME Shell with it. The login default is Sway, or i3 when that is the session you installed, so the gear does not open the GNOME overview. `./install.sh --dm lightdm` is the login screen without GNOME. A login screen that is already installed stays as it is unless you pass `--dm`.

## The Sway session

The bar is Waybar, in Nord. Terminator is Nord and starts zsh. Kitty uses the same background `#1a1a1a` and the same 16 colors. The old Kitty theme is `config/kitty/kitty.conf.tokyo-night`.

| Key | Action |
|---|---|
| Super+Return | Terminator |
| Super+D | Rofi, on the screen that has focus |
| Super+Tab | Jump to a window by its title |
| Super+grave | Back to the previous workspace. The key is left of 1 |
| Super+Escape | Lock the screen now |
| Super+Shift+V | CopyQ |
| Super+N | Notification history |
| Super+Shift+N | Night light on or off |
| Super+Shift+R | Restart Sway and load config changes |
| Print | Select a region and annotate it |
| Shift+Print | Save every screen and copy it |
| Super+Print | Save a region and copy it |
| Ctrl+Print | Save the focused screen |
| Super+Alt+R | Start or stop a screen recording |

Screenshots go to `~/Pictures/screenshots`. Recordings go to `~/Videos/recordings` and include the speaker. OBS is there when you also need the microphone or the camera. On i3, Peek is the recorder and Dunst shows notifications.

The screen locks after 3 minutes, and again before sleep. On battery, with the lid still open, the machine suspends after 15 minutes. Closing the lid suspends immediately. When the disk has swap, a laptop then hibernates after one hour. A desktop is left on Debian's own sleep settings. The power menu is the button at the right of the bar.

Bluetooth starts with the session. Click the name in the bar to pair a device. Sound is PipeWire. Scroll the volume in the bar, click it for the mixer, or use the volume keys. A headset uses the same control. HDMI audio stays off until you enable that profile in the mixer.

Night light uses London unless `machines/<hostname>/gammastep.ini` says otherwise. Slack starts when the Slack package is installed. Screen sharing uses the wlroots portal, so a browser or Slack can share a window. A full-screen video is allowed to hold the lock off.

These programs start at login. Reloading Sway does not start them.

## Shell, git, and nano

`~/.config/shell/aliases` adds `gs`, `gl`, `gd`, `ll`, `v`, and `n`. Git aliases (`git st`, `git lg`, `git unstage`) come from `~/.config/git/workflow.conf`. If `~/.gitconfig` already exists, the installer copies it to `~/.gitconfig.bak.<time>` and only adds an include line. Your name, email, and credential helper stay. On a brand new machine, with no gitconfig yet, it sets the name `davidestf` and `davide@protoweb.me`.

Nano reads `~/.nanorc`, which turns on the syntax files Debian ships and shows line numbers.

Every file the installer replaces is renamed first, for example `~/.config/terminator/config.bak.20261216...`. The previous copy is still on disk.

## Claude Code and Grok Build

Claude Code and Grok Bot install with apt. Grok Build installs into your home directory. All three are included with `--desktop-only`. `psql` comes from `postgresql-client`.

| Command | Installer | Where it lives |
|---|---|---|
| `claude` | Anthropic's apt repo, package `claude-code` | `/usr/bin/claude` |
| `grok` | `https://x.ai/cli/install.sh` | `~/.grok/bin/grok`, also linked from `~/.local/bin` |
| Grok Bot | Cursor's apt repo, package `grok-bot` | the Grok Bot application |

Open a new terminal and run `claude` or `grok` once. Each opens a browser so you can sign in. Nothing from those accounts is stored in this repo. If a download fails, the rest of the install still finishes. Run `./install.sh` again later and it will retry a missing Grok install. An existing `~/.grok/bin/grok` is left as it is.

zsh puts `~/.local/bin` and `~/.grok/bin` ahead of `/usr/bin`, so the user-installed `claude` and `grok` win over the apt package. Ctrl+R searches command history with `fzf`. The login shell stays bash unless you pass `--login-shell zsh`. The keyboard layout is `gb` for the login screen and for Sway.

## Try it before you merge

`./install.sh --dry-run` prints the plan and changes nothing on this laptop.

A full `./install.sh` installs `virsh`, `virt-install`, `virt-manager`, and QEMU, loads the KVM module for this CPU, and adds you to `libvirt` and `kvm`. Log out and back in once so those groups apply. The test uses `qemu:///system`. If `/dev/kvm` is missing, load the module first (`kvm_amd` on AMD, `kvm_intel` on Intel). If the tools are not installed yet:

```bash
sudo apt install qemu-system-x86 libvirt-daemon-system libvirt-clients virtinst cloud-image-utils ovmf
sudo modprobe kvm_amd
sudo virsh net-start default
sudo usermod -aG libvirt,kvm "$USER"
```

Then:

```bash
./test-vm.sh            # desktop and the shell setup
./test-vm.sh --full     # also Docker, Ansible, Go, and libvirt
./test-vm.sh --destroy  # delete the VM when you are done
```

The VM is named `debian-desktop-test`. It does not use your home directory. View it with Remmina over VNC at `127.0.0.1:5900`. Do not open it with virt-viewer. On this ThinkPad that display crashed the machine.

## A different computer

Plug the screens in, log into Sway, and save what is connected:

```bash
./install.sh --capture
```

The first capture writes `machines/<hostname>/outputs.conf`. Later captures write `outputs.captured.conf` so an unplugged dock monitor is not deleted from a layout you already saved. Copy the blocks you want into `outputs.conf`, run `./install.sh` again, then press Super+Shift+R.

Optional files in that directory:

| File | What it changes |
|---|---|
| `wm` | `sway`, `i3`, or `both` |
| `outputs.conf` | Sway screen names, resolution, position |
| `input.conf` | Replaces the UK keyboard in `config.d/20-input.conf` |
| `waybar.config` | Bar for this computer only. The shared bar is on every screen. |
| `gammastep.ini` | Night-light location. The shared file uses London. |
| `autostart.cmds` | Extra programs, one command per line. Missing programs are skipped. |
| `i3-screens.sh` | Replaces the i3 `xrandr` script |

## What is installed

Debian packages are listed in `packages/`. A package missing from that Debian release is skipped, so testing and stable can share the script. VSCodium comes from its own apt repo and is installed with the desktop, including `--desktop-only`. The full install also adds `virsh`, `virt-install`, `virt-manager`, `cloud-localds`, and the QEMU package for this CPU. It loads `kvm_amd` or `kvm_intel`, enables `libvirtd`, starts the default NAT network, and adds you to the `libvirt` and `kvm` groups. Those groups apply at the next login, which is when `./test-vm.sh` can run.

Kitty, WireGuard (`wg`), CopyQ, Brave, Chromium, Spotify, LibreOffice, Transmission, and Peek are installed too. Kitty's config is `config/kitty/kitty.conf`. CopyQ is Super+Shift+V.

These come from the vendor, not from Debian. The script takes the current stable build and does not copy logins, vaults, or workspaces:

| App | How |
|---|---|
| Proton Pass, Authenticator, Mail, Meet | Proton's version list, sha512 checked |
| Yaak, Bitwarden | Latest GitHub release, sha256 checked when GitHub publishes one |
| Brave, Spotify | Signed apt repos |
| Slack | The deb linked from slack.com. It starts at login when the binary is there. |
| Keybase | Official deb. Its apt repo stays off, because that repo breaks apt |
| Zoom | `zoom.us/client/latest`, and only when Zoom is not already installed |
| Claude Code | Anthropic's signed apt repo, package `claude-code` |
| Grok Build | `https://x.ai/cli/install.sh`, into your home directory |
| Grok Bot | Cursor's signed apt repo, package `grok-bot` |
| GitHub CLI, Terraform, OpenTofu | Each vendor's signed apt repo: `gh`, `terraform`, and `tofu` |
| UpCloud CLI, OpenBao | The current GitHub release deb: `upctl` and `bao` |
| `psql` | Debian package `postgresql-client` |

Sign in after the first launch. An arm64 machine skips the apps that the vendor only publishes for amd64. Claude Code and Grok Build publish both amd64 and arm64.

WireGuard tunnel files in `/etc/wireguard` hold private keys, so they stay on the machine. Copy those yourself, or create a new tunnel.

The installer does not copy SSH keys, browser profiles, password vaults, or chat history, and it does not put passwords in git. API credentials belong in `~/.config/private/env`, copied from `dotfiles/private-env.example`. That directory is mode `700` and the file is mode `600`. `~/.zshrc` only sources it.

## Running it again

A second `./install.sh` is the reinstall. It renames each file it replaces, for example `~/.zshrc.bak.<time>`, then copies the repo version. It does not log you out, and it leaves the current login screen alone unless you pass `--dm`.

It stops before changing anything if `~/.zshrc` still contains `UPCLOUD_PASSWORD` or `PKR_VAR_UPCLOUD_PASSWORD`. Move those lines into `~/.config/private/env` first. The new `~/.zshrc` sources that file, so the passwords stay available and they are not written into the backup.

`machines/<hostname>/waybar.config` replaces the whole bar for that computer. The eclipse bar keeps the PipeWire volume widget from the shared config, and it is drawn on the laptop panel only.

Grok Build's own installer runs only when `grok` is not already installed. It would otherwise append a PATH block to the rc file of the login shell. The installed `~/.zshrc` already puts `~/.local/bin` and `~/.grok/bin` on `PATH`. Nothing under `~/.claude`, `~/.grok`, `~/.cursor`, or a project tree is deleted, and nothing from those accounts is written into this repo.

## Layout of the repo

- `install.sh` is the entry point. `setup-sway-install.sh` and `setup-i3-install.sh` call it.
- `sway-config/` is the shared Wayland session. `config/` is the i3 session.
- `dotfiles/` is Vim, Neovim, tmux, and zsh.
- `machines/eclipse/` is this ThinkPad: panel `eDP-1` under HDMI `HDMI-A-1`, bar on the laptop screen.
- `test-vm.sh` builds a throwaway Debian VM and runs this installer inside it.
