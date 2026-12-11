#!/usr/bin/bash
# Main image build. Keep the layered package list short: apps that work fine
# as Flatpaks are installed per machine by workstation-flatpaks.service.
set -euxo pipefail

FEDORA="$(rpm -E %fedora)"

### Repos #####################################################################
# RPM Fusion (free + nonfree). VS Code, 1Password and the NVIDIA container
# toolkit repos are .repo files in system_files/etc/yum.repos.d.
# (VS Code's repo is only used by the dev container, toolbox/.)
dnf -y install \
  "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA}.noarch.rpm" \
  "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA}.noarch.rpm"

### Multimedia codecs ##########################################################
# Swap Fedora's patent-trimmed ffmpeg for RPM Fusion's full build.
if rpm -q ffmpeg-free >/dev/null; then
  dnf -y swap ffmpeg-free ffmpeg --allowerasing
fi

### NVIDIA (gaming + CUDA + containers) #######################################
dnf -y install --exclude=akmod-nvidia,akmods,kernel-devel \
  /tmp/kmod/kmod-nvidia-*.rpm \
  xorg-x11-drv-nvidia \
  xorg-x11-drv-nvidia-cuda \
  xorg-x11-drv-nvidia-power \
  nvidia-container-toolkit \
  nvtop
# Never ship akmods: it would try to rebuild at boot on a read-only /usr.
if rpm -q akmod-nvidia; then echo 'akmod-nvidia leaked in'; exit 1; fi
systemctl enable nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service
systemctl enable nvidia-cdi.service

### 1Password (desktop app + CLI) #############################################
# /opt is a symlink to /var/opt on bootc systems, and /var is not part of the
# image. Install there, then move the app into /usr/lib and link it back at
# boot (usr/lib/tmpfiles.d/1password.conf). Fixed GIDs keep the setgid
# helpers working; sysusers.d recreates the groups on the installed system.
mkdir -p /var/opt
groupadd -g 1500 onepassword
groupadd -g 1501 onepassword-cli
dnf -y install 1password 1password-cli
mv /var/opt/1Password /usr/lib/1Password
chgrp onepassword /usr/lib/1Password/1Password-BrowserSupport
chmod 2755 /usr/lib/1Password/1Password-BrowserSupport
chmod 4755 /usr/lib/1Password/chrome-sandbox
rm -rf /var/opt

### Base tools, virtualization, audio ########################################
# Editors and compilers live in the "dev" distrobox (toolbox/), not here.
# git and vim stay on the host for recovery and quick edits.
dnf -y install --setopt=install_weak_deps=False \
  vim-enhanced git git-lfs \
  qemu-kvm libvirt-daemon-kvm libvirt-daemon-config-network virt-install virt-manager \
  edk2-ovmf swtpm \
  distrobox podman-compose \
  gamemode \
  pipewire-jack-audio-connection-kit

### Rust CLI tools ############################################################
# Small single binaries, so they live in the image. Fedora packages most;
# the rest come from each project's official GitHub release (latest).
dnf -y install --setopt=install_weak_deps=False \
  ripgrep fd-find bat eza zoxide git-delta hyperfine tokei du-dust dua-cli atuin

gh_release() {  # repo asset member-in-archive installed-name
  local url="https://github.com/$1/releases/latest/download/$2" tmp
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/asset" "$url"
  case "$2" in
    *.tar.gz|*.tar.xz) tar -xf "$tmp/asset" -C "$tmp"; install -m0755 "$tmp/$3" "/usr/bin/$4" ;;
    *)                 install -m0755 "$tmp/asset" "/usr/bin/$4" ;;
  esac
  rm -rf "$tmp"
}
gh_release 01mf02/jaq          jaq-x86_64-unknown-linux-musl                 -                                  jaq
gh_release YS-L/csvlens        csvlens-x86_64-unknown-linux-gnu.tar.xz       csvlens-x86_64-unknown-linux-gnu/csvlens csvlens
gh_release ClementTsang/bottom bottom_x86_64-unknown-linux-musl.tar.gz       btm                                btm
gh_release starship/starship   starship-x86_64-unknown-linux-musl.tar.gz     starship                           starship
gh_release tealdeer-rs/tealdeer tealdeer-linux-x86_64-musl                   -                                  tldr
# Not packaged and no stable release URL: install per user with
# `cargo binstall procs sd` if wanted.

### iCloud Drive (rclone) #####################################################
# rclone's iclouddrive backend; see usr/lib/systemd/user/rclone-icloud.service.
dnf -y install rclone fuse3

# Optional: Wine + yabridge so Windows VST plugins load in a Linux DAW.
# Off by default because Wine is large. Build with --build-arg ENABLE_WINE_YABRIDGE=1.
# yabridge comes from the Audinux COPR, limited to yabridge packages only.
if [[ "${ENABLE_WINE_YABRIDGE:-0}" == 1 ]]; then
  cat > /etc/yum.repos.d/audinux-yabridge.repo <<'REPO'
[audinux-yabridge]
name=Audinux COPR (yabridge only)
baseurl=https://download.copr.fedorainfracloud.org/results/ycollet/audinux/fedora-$releasever-$basearch/
gpgcheck=1
gpgkey=https://download.copr.fedorainfracloud.org/results/ycollet/audinux/pubkey.gpg
includepkgs=yabridge*
enabled=1
REPO
  dnf -y install wine yabridge
fi

# brltty (braille displays) claims common USB serial chips such as the CH340.
# Mask its udev rules so those adapters stay usable as serial ports.
mkdir -p /etc/udev/rules.d
for r in /usr/lib/udev/rules.d/*brltty*.rules; do
  if [[ -e "$r" ]]; then ln -sf /dev/null "/etc/udev/rules.d/$(basename "$r")"; fi
done

# Steam controller / VR udev rules (needed because Steam runs as a Flatpak).
curl -fsSL -o /usr/lib/udev/rules.d/60-steam-input.rules \
  https://raw.githubusercontent.com/ValveSoftware/steam-devices/master/60-steam-input.rules
curl -fsSL -o /usr/lib/udev/rules.d/60-steam-vr.rules \
  https://raw.githubusercontent.com/ValveSoftware/steam-devices/master/60-steam-vr.rules

### Permissions and services ##################################################
chmod 0440 /etc/sudoers.d/90-asdf
chmod 0755 /usr/bin/dev-update /usr/libexec/workstation-setup /usr/libexec/workstation-flatpaks /usr/libexec/windows-grub-entry

systemctl enable workstation-setup.service workstation-flatpaks.service windows-grub-entry.service
systemctl enable var-mnt-data.automount
systemctl enable bootc-stage-updates.timer
systemctl --global enable dev-container.service
# The stock timer stages AND reboots. On a desktop we only stage; the update
# applies on the next reboot you choose.
systemctl disable bootc-fetch-apply-updates.timer 2>/dev/null || true

### Clean up ##################################################################
dnf clean all
rm -rf /var/cache/* /var/log/*
# /tmp/kmod is a read-only bind mount; clear everything else in /tmp.
find /tmp -mindepth 1 -maxdepth 1 ! -name kmod -exec rm -rf {} +
