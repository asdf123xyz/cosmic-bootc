# Fedora COSMIC kickstart installer

A USB installer that sets up **regular Fedora 45 with the COSMIC desktop**
(the same packages as the COSMIC spin, updated with `dnf`) next to Windows,
with no questions asked, and adds the workstation extras: NVIDIA, CUDA,
native Steam, real-time-friendly audio, 1Password, VS Code, dev tools, Rust
CLI tools and the shared data partition.

This replaces the bootc image in the rest of this repo as the way to install
the PC. Nothing here depends on it.

## What gets installed

| Item | How |
|---|---|
| COSMIC desktop, Firefox, LibreOffice, printing, multimedia | `@^cosmic-desktop-environment`, the COSMIC spin's package set. It's a network install: every package comes from the Fedora/RPM Fusion mirrors and their updates repos, so the system is current on first boot |
| NVIDIA driver (open kernel modules), CUDA driver libs, `nvidia-smi`, nvtop | RPM Fusion `akmod-nvidia`. The module is built during install, and akmods rebuilds it on every kernel update |
| NVIDIA Container Toolkit | NVIDIA's repo. `nvidia-cdi.service` writes the CDI spec each boot, so Podman containers can use any GPU |
| CUDA toolkit 13 (nvcc, cuBLAS, ...) in `/usr/local/cuda`, on PATH | NVIDIA's CUDA repo, toolkit only (`cuda-toolkit-13`): its driver packages are excluded, so the driver stays RPM Fusion's. Uses NVIDIA's Fedora 44 repo until a Fedora 45 one has CUDA. Python ML stacks still belong in containers or venvs |
| Steam (native RPM), steam-devices, gamemode | RPM Fusion nonfree. Native rather than Flatpak, because Flatpak Steam on COSMIC didn't pass Steam Input to some games |
| Full ffmpeg codecs | `ffmpeg-free` swapped for RPM Fusion's `ffmpeg` |
| Real-time audio | Kernel args `preempt=full threadirqs`, rtprio/memlock limits for `@audio`, PipeWire small-buffer config, JACK compatibility |
| 1Password app + CLI, VS Code | Vendor repos, so `dnf upgrade` updates them |
| Vim, Emacs, git, git-lfs, gcc/g++, clang, lldb, gdb, make, cmake, ninja, rustup, uv, just, jq | Fedora packages, on the host |
| Rust CLI tools: ripgrep, fd, bat, eza, zoxide, delta, hyperfine, tokei, dust, dua, atuin; jaq, csvlens, bottom, starship, tealdeer | Fedora packages; the last five from each project's GitHub release into `/usr/local/bin` (refresh by re-downloading) |
| GNOME Keyring (+ Seahorse "Passwords and Keys") as the password store, unlocked at login | Replaces KDE Wallet: removed if nothing needs it, otherwise disabled. `files/usr/local/libexec/use-gnome-keyring` does it; run it with sudo on an existing install, then log out and in |
| Podman, podman-compose, Distrobox, libvirt/QEMU, virt-manager | Fedora packages |
| AppImage support: `fuse-libs` (FUSE 2) + Gear Lever | Open an AppImage with Gear Lever to get an icon and app-menu entry; it also updates them |
| rclone + iCloud Drive mount unit | See "iCloud" in the [main README](../README.md#icloud) (paths are the same) |
| Discord, Slack, Audacity, Chromium, ProtonUp-Qt, qpwgraph, Flatseal, COSMIC Tweaks, Gear Lever | Flatpaks from Flathub, installed on first boot (`files/usr/local/share/workstation/flatpaks.list`) |

User `asdf` gets passwordless sudo and the groups `wheel audio video render kvm libvirt dialout gamemode`.

## The disk: what it deletes and what it keeps

The installer finds the disk holding the **Windows EFI partition** and works
only on that disk:

- **Deleted:** partitions with a Linux filesystem (btrfs, ext2/3/4, xfs,
  swap), i.e. a previous Linux install, **including its home folder**. Back up
  anything you want from it first.
- **Kept untouched:** Windows, the Microsoft reserved and recovery partitions,
  the NTFS **Data** partition and any other non-Linux partition. The EFI
  partition is reused **without formatting** (Fedora adds its bootloader next
  to Windows').
- **Stops before changing anything** if: it booted in legacy BIOS mode, no
  Windows is found (unless the machine has a single, completely empty disk,
  e.g. a test VM), a BitLocker/LUKS/LVM partition is on the disk, or there is
  less than 100 GiB of unallocated space plus old Linux partitions.

Before deleting anything it prints the partitions it is about to remove and
**waits 60 seconds. Power off in that time to cancel.**

New layout in the freed space: 2 GiB ext4 `/boot` (dnf keeps two kernels), and btrfs for the rest with
`root` (`/`) and `home` (`/home`) subvolumes. Swap is Fedora's default zram.

## Use it

1. Windows: Fast Startup and hibernation off (so the Data partition mounts).
2. Download the `fedora-cosmic-installer` artifact from the latest
   [build-kickstart-iso run](../../../actions/workflows/kickstart-iso.yml)
   (sign in to GitHub) and check it against the `.sha256` file.
3. Write it to a USB stick with Fedora Media Writer (or Rufus in DD mode).
4. Plug in **Ethernet** (packages come from the Fedora mirrors), boot the
   stick in UEFI mode, and pick the first menu entry. It runs by itself and
   reboots into Fedora when done (20–40 min, depending on the mirror).
5. **First login: leave the password empty**, then open a terminal and run
   `passwd` straight away. No password is baked into the ISO, because anyone
   signed in to GitHub can download it.
6. Check: `nvidia-smi`, `cat /proc/cmdline` (look for `preempt=full`),
   `findmnt /mnt/data`, and
   `podman run --rm --device nvidia.com/gpu=all docker.io/nvidia/cuda:12.9.1-base-ubi9 nvidia-smi`.

Logs on the new system: `/root/ks-post.log` (everything), and
`/root/ks-post-warnings.log` if a step failed but the install carried on (for
example a GitHub download or the NVIDIA build, which akmods then retries on
first boot). During install, press Ctrl+B then 2 for a shell; the disk checks
are in `/tmp/ks-pre.log`.

## Shared data partition

Mounted at **`/mnt/data`**: any NTFS partition labelled `data` in any letter
case, with the kernel's `ntfs3` driver, owned by `asdf`. It uses `nofail`, so
a missing partition never holds up boot. The file manager is told to ignore
it, so it isn't mounted a second time (two mounts of one NTFS volume can
corrupt it). If Windows wasn't shut down cleanly, ntfs3 refuses to mount it:
check `journalctl -u mnt-data.mount`.

- **Steam library**: Steam → Settings → Storage → Add Drive → `/mnt/data/SteamLibrary`.
  Proton prefixes (`steamapps/compatdata`) must live on a Linux filesystem:
  symlink that folder into your home.
- **AI models**: `/mnt/data/ai/{ollama,huggingface,models}`. Magnitude's
  `~/.magnitude/models` is linked to `/mnt/data/ai/magnitude/models`.

## Booting Windows

GRUB gets a **Windows** entry from `/boot/grub2/custom.cfg` (no os-prober
needed) and the menu is always shown. Fedora stays the default; to make
Windows the default, run `sudo grub2-editenv - set saved_entry=windows`.

## Controllers and USB serial

- Valve's `steam-devices` rules plus `70-gamepad-hidraw.rules` (third-party
  PlayStation-style pads) give Steam Input the raw HID access it needs.
- USB serial adapters (`ttyUSB*`, `ttyACM*`) work without sudo, brltty is kept
  off them, and Chromium's Web Serial works. See "USB serial devices" in the
  [main README](../README.md#usb-serial-devices).

## Updates

`sudo dnf upgrade` (or the COSMIC Store), then reboot when a new kernel
arrives. akmods builds the NVIDIA module for the new kernel during the
upgrade; if `nvidia-smi` fails after a reboot, wait a few minutes and reboot
again. Btrfs snapshots before upgrades (snapper) are worth adding.

## Files

- `ks.cfg`: the kickstart template (partitioning in `%pre`, packages, `%post`).
- `files/`: copied onto `/` on the new system (repo files, sudoers, audio
  limits, PipeWire config, udev rules, systemd units, scripts).
- `build-iso.sh`: renders `out/ks.cfg` (the template with `files/` embedded)
  and builds `out/fedora-cosmic-installer.iso` from the official Fedora
  Everything netinstall ISO with `mkksiso`, then checks that the EFI boot
  partition's menu really points at the kickstart. `--ks-only` renders the kickstart only.
- `../.github/workflows/kickstart-iso.yml`: validates the kickstart and
  builds the ISO on every change.

## Building the ISO locally

On Fedora (or Fedora on WSL), as root or with sudo:

    sudo dnf install lorax mtools xorriso curl


    kickstart/build-iso.sh     # first run downloads the netinstall ISO (~1 GB, cached in .cache/)

## Settings

The time zone comes from a repository variable named `TIMEZONE` (Settings →
Secrets and variables → Actions → Variables), defaulting to
`America/New_York`. Set it to yours before building: the hardware clock is
kept in **local time**, as Windows expects, so a wrong time zone here makes
Windows' clock wrong by the difference.

To change it after install: `sudo timedatectl set-timezone Area/City`, check
`timedatectl` says `RTC in local TZ: yes`, then in Windows use Settings →
Time & language → Date & time → Sync now once.

Alternative: make Windows keep the hardware clock in UTC instead (registry
`HKLM\System\CurrentControlSet\Control\TimeZoneInformation`, DWORD
`RealTimeIsUniversal` = 1, then reboot) and on Linux run
`sudo timedatectl set-local-rtc 0`. Either way works; just don't mix them.

## Testing in a VM

With no Windows present, the installer uses a disk only if it's the single
internal disk and has no partitions at all. So a VM needs EFI enabled, one
new empty virtual disk of 120 GB or more, and NAT networking. The NVIDIA
packages install fine without an NVIDIA card; the driver just doesn't load.
