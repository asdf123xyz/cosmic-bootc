# Hands-off dual-boot installer

`ks.cfg` is a kickstart that installs cosmic-bootc next to Windows with no
questions. The `build-installer-iso` workflow embeds it into the official
Fedora COSMIC Atomic ISO.

## What it does

1. Finds the EFI partition that holds Windows Boot Manager, and the disk it's on.
2. Stops (before touching anything) if there's a BitLocker partition on that
   disk, or less than 100 GiB of unallocated space.
3. Reuses the EFI partition **without formatting it**, and creates a 1 GiB
   ext4 `/boot` plus a btrfs root in the unallocated space. Existing
   partitions are never deleted, resized or formatted (`clearpart --none`).
4. Installs `ghcr.io/asdf123xyz/cosmic-bootc:latest` straight from the
   registry, so it needs a network connection (Ethernet is simplest).
5. Creates user `asdf`, sets the hardware clock to local time (what Windows
   expects), and reboots.

## Use it

1. Shrink Windows first so there's at least 100 GiB unallocated, and turn off
   Fast Startup.
2. Download the `cosmic-bootc-installer` artifact from the latest
   [build-installer-iso run](../../actions/workflows/iso.yml) (sign in to GitHub).
   Check it against the `.sha256` file.
3. Write it to a USB stick with Fedora Media Writer (or Rufus in DD mode).
4. Plug in Ethernet, boot the stick, and pick the first menu entry. It runs
   by itself and reboots into Fedora when done (10–30 min).
5. **First login: leave the password empty**, then open a terminal and run
   `passwd` straight away. (No password is baked into the ISO, because the
   ISO is downloadable by anyone signed in to GitHub.)
6. The GRUB menu gets a **Windows** entry from the second boot onwards.

The installer log is on the new system at `/root/ks-post.log`, and the disk
checks are logged at `/tmp/ks-pre.log` during install (press Alt+F2 for a shell).

## Testing in a VM

With no Windows on the machine, the installer uses a disk only if it's the
single internal disk and has no partitions at all. So a VM test needs:

- **EFI enabled** (VirtualBox: Settings → System → Enable EFI).
- **One new, empty virtual disk** of 120 GB or more (dynamically allocated is fine).
- **NAT networking** (the default), since the OS image is pulled during install.

If the installer stops, the reason is printed in a banner, and is also in
`/tmp/ks-pre.log`: press Ctrl+B then 2 for a shell, and run `cat /tmp/ks-pre.log`.

## Building the ISO locally

`install/build-iso.sh` is the same script CI runs. On Linux or WSL with
`xorriso`, `curl` and `util-linux`:

    install/build-iso.sh            # first run downloads the Fedora ISO (~2.8 GB, cached in .cache/)

A rebuild then takes under a minute. The result is `out/cosmic-bootc-installer.iso`.

## Settings

Set the timezone with a repository variable named `TIMEZONE` (e.g.
`Europe/Berlin`) under Settings → Secrets and variables → Actions → Variables.
It defaults to UTC.

## Without the custom ISO

Boot the stock Fedora COSMIC Atomic ISO, press `e` on the first menu entry,
and add this to the end of the `linux` line, then Ctrl+X:

    inst.ks=https://raw.githubusercontent.com/asdf123xyz/cosmic-bootc/main/install/ks.cfg

(This way the timezone is UTC; change it after install with
`timedatectl set-timezone`.)
