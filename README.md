# cosmic-bootc: a Fedora COSMIC workstation image

> **Now installing with a kickstart instead.** The PC is moving to regular
> Fedora COSMIC (dnf/rpm) installed by the hands-off USB installer in
> [`kickstart/`](kickstart/README.md). The bootc image below still builds,
> but is no longer the recommended install.

A Fedora 45 image built on the official **COSMIC Atomic** bootc image, with
NVIDIA (RPM Fusion), real-time-friendly audio, 1Password, dev tools and
virtualization baked in. GitHub Actions rebuilds it daily and pushes it to
`ghcr.io/asdf123xyz/cosmic-bootc`, and the PC pulls updates with `bootc`.

## What goes where

The rule: the image holds drivers, system services and tools that need deep
OS integration. Everything else lives in Flatpak, your home folder, or a
container, so the core stays small and updates stay safe.

| Item | Where | Why |
|---|---|---|
| COSMIC desktop | Base image | Comes from Fedora's COSMIC Atomic |
| NVIDIA driver, CUDA libs, `nvidia-smi` | Image (RPM Fusion) | Kernel module must match the kernel. Built in a throwaway stage, so no compiler/kernel-devel ships just for it |
| NVIDIA Container Toolkit | Image | Lets Podman containers (Ollama, llama.cpp, PyTorch) use the GPU via CDI |
| Real-time audio | Image: `preempt=full threadirqs`, rtprio limits, PipeWire small-buffer config | Fedora's kernel switches to full preemption at boot. A separate RT kernel would break the NVIDIA module and buys little more |
| Full ffmpeg codecs | Image (RPM Fusion) | |
| 1Password app + CLI | Image (1Password repo) | The Flatpak can't do browser integration or the SSH agent well |
| VS Code, Emacs, gcc/g++, clang, gdb, lldb, make, cmake, ninja, rustup, uv, just | **`dev` distrobox** (see below) | Keeps the host image small; the dev tools update on their own image |
| git, Vim | Image | Needed on the host for recovery and quick edits |
| Rust CLI tools: ripgrep, fd, bat, eza, zoxide, delta, hyperfine, tokei, dust, dua, atuin (Fedora packages); jaq, csvlens, bottom, starship, tealdeer (official GitHub releases, refreshed each build) | Image | Tiny binaries. procs and sd aren't packaged: `cargo binstall` them in your home if wanted |
| rclone + iCloud Drive mount unit | Image | See "iCloud" below |
| Rust toolchain itself | Home (`rustup default stable` inside `dev`) | Updates on its own schedule, no image rebuild |
| libvirt/QEMU, virt-manager, Podman, Distrobox | Image | System services |
| Steam, Discord, Slack, Audacity, Chromium, ProtonUp-Qt, qpwgraph, Flatseal | Flatpak (installed on first boot) | Sandboxed, update independently. Steam as a Flatpak keeps ~1 GB of 32-bit libraries out of the image |
| Claude desktop | Per user | Anthropic's Linux beta ships only as a .deb so far. Use the community `claude-desktop-rpm` script (installs to ~/.local, works on Atomic) |
| ChatGPT desktop | Per user | OpenAI's RPM has no dnf repo. Run it from a Fedora Distrobox and `distrobox-export --app` it to the menu |
| Magnitude (local AI) | Per user: `curl -fsSL https://magnitude.dev/install.sh \| sh` (CLI, no sudo, installs to `~/.magnitude`, updates itself) | Keeps the base small. Models are shared with Windows through `~/.magnitude/models` → `/var/mnt/data/ai/magnitude/models` |
| CUDA toolkit, Python ML stacks | Containers / Distrobox | Huge and version-sensitive. Keep them out of the OS |

## Files

- `Containerfile`: two stages. Stage 1 builds `kmod-nvidia` with akmods (signed with your Secure Boot key if given). Stage 2 is the real image.
- `build_files/build-nvidia-kmod.sh`, `build_files/build.sh`: the build steps.
- `system_files/`: copied onto `/`: repo files, kernel args (`usr/lib/bootc/kargs.d`), sudoers, audio limits, systemd units, first-boot scripts.
- `system_files/usr/share/workstation/flatpaks.list`: the Flatpak app list.
- `.github/workflows/build.yml`: daily build of both images, push to GHCR, keyless cosign signature.
- `toolbox/`: the `dev` distrobox image (`Containerfile`, `packages.txt`).
- `Justfile`: `just build`, `just mok-gen`, `just iso`.

## The `dev` container

Editors and compilers live in a [distrobox](https://distrobox.it) called
`dev`, built from `toolbox/Containerfile` by the same CI workflow and
published as `ghcr.io/asdf123xyz/cosmic-dev`.

- **Created automatically** on your first login (`dev-container.service`, a
  user unit). The first pull takes a few minutes. Check progress with
  `journalctl --user -u dev-container -f`.
- **VS Code and Emacs** are exported to the app menu, so they launch like
  normal apps but run inside `dev`. `distrobox enter dev` gives you a shell.
- **Your home folder is shared**, so projects, `~/.cargo`, `~/.rustup`, uv's
  cache and dotfiles are the same inside and outside. The 1Password SSH agent
  works inside too, since its socket is in your home.
- **The GPU is available inside** (`nvidia=true`), for CUDA builds.
- **To add a tool for good**, add it to `toolbox/packages.txt`. A quick
  `sudo dnf install` inside `dev` works too, but is lost on the next update.
- **Update** with `dev-update`, which recreates `dev` from the newest image.
  Your home folder is untouched.
- **Podman from inside `dev`**: run `distrobox-host-exec podman ...`, or point
  VS Code's Dev Containers "Docker Path" at a wrapper that does.

## USB serial devices

USB serial adapters and dev boards (`/dev/ttyUSB*`, `/dev/ttyACM*`) work
without sudo:

- A udev rule gives whoever is logged in at the desktop access to them, and
  `asdf` is also in the `dialout` group (for SSH sessions and tools that
  check the group).
- brltty's udev rules are masked so it can't grab CH340-style adapters.
- **Web Serial in Chromium** works: the Chromium Flatpak gets `--device=all`
  and read access to `/run/udev`. Open a page that uses Web Serial and pick
  the port from the prompt.
- If a board resets or disappears right after plugging in, ModemManager may be
  probing it: `sudo systemctl mask --now ModemManager` if you have no
  mobile-broadband modem.

## The user, sudo, SSH

- **User `asdf`** is created in the installer (so you set your own password).
  The image then adds it to `wheel, audio, video, render, kvm, libvirt` on
  every boot (`workstation-setup.service`).
- **Passwordless sudo**: `/etc/sudoers.d/90-asdf`.
- **SSH keys**: no private keys in the image, ever (the image is public).
  Store them in 1Password and use its SSH agent. `~/.ssh/config` is seeded to
  point at it, and 1Password on Windows offers the same agent, so the same
  keys work in both OSes. Public keys you want to allow *into* this PC go in
  `usr/share/workstation/ssh/authorized_keys`.
- Personal dotfiles (git config, shell, editor) are better kept in a
  dotfiles repo with **chezmoi** than baked into the image.

## Multiple NVIDIA GPUs

- One open NVIDIA kernel module serves every supported card (Turing / RTX 20xx and newer; required for RTX 50xx).
- External GPUs over OCuLink aren't hot-pluggable. Connect and power them **before** booting.
- Games render on the GPU that drives the display, so plug monitors into the main card.
- AI containers can use any GPU. Pick with `--device nvidia.com/gpu=0` / `=1` / `=all`, or `CUDA_VISIBLE_DEVICES` inside. `nvidia-smi -L` shows the numbering. The CDI spec is regenerated every boot, so adding a card needs no change.
- llama.cpp-style engines can split a model across cards to pool VRAM.

## iCloud

- **iCloud Drive**: rclone has an iCloud Drive backend. Run `rclone config` once
  (new remote, name it `icloud`, type `iclouddrive`, sign in with your Apple ID and
  2FA code), then `systemctl --user enable --now rclone-icloud` to mount it at
  `~/iCloud`. It doesn't work if Advanced Data Protection is on, and Apple's
  session expires every few weeks, so re-run `rclone config reconnect icloud:`
  when the mount stops working.
- **iCloud Passwords**: Apple has no Linux app or Linux browser extension. On
  Windows, the iCloud for Windows app + browser extension works. On Linux, the
  practical options are icloud.com in the browser, or importing them into
  1Password (which you're already setting up on both OSes).

## Shared data partition

Mounted at **`/var/mnt/data`** (bootc's `/mnt` is `/var/mnt`). The image
finds it by filesystem label: any **NTFS partition labelled `data`, in any
letter case** (`DATA`, `Data`...). It's mounted with the `ntfs3` driver,
owned by `asdf`, as soon as it appears, and with `nofail`, so a missing or
renamed partition never hangs boot or programs: the folder is just empty.

- The file manager is told to ignore that partition, so it isn't mounted a
  second time under `/run/media`. Two mounts of one NTFS volume can corrupt it.
- If Windows wasn't shut down cleanly (Fast Startup or hibernation on), ntfs3
  refuses to mount it. Check with `journalctl -u var-mnt-data.mount`.
- To use another label or filesystem, edit
  `system_files/usr/lib/udev/rules.d/80-shared-data.rules` and
  `system_files/usr/lib/systemd/system/var-mnt-data.mount`.

Steam and Audacity get Flatpak access to it automatically.

## Install (dual boot)

**Hands-off:** use the installer ISO built from `install/ks.cfg`. It only uses
unallocated space and never touches existing partitions. See
[install/README.md](install/README.md).

**Manual**, with the stock ISO:

1. Prepare the disk (free space for Linux, `DATA` partition, Fast Startup off).
2. Boot the official **Fedora COSMIC Atomic 45** ISO and choose manual (custom) partitioning. Never use automatic partitioning, `bootc install to-disk` or a kickstart that clears the disk: Windows shares this drive.
   - Existing EFI partition → mount at `/boot/efi`, **do not format**. It only holds the bootloader; kernels go to `/boot`.
   - New 1 GiB ext4 → `/boot`.
   - New btrfs → `/` (Anaconda creates the subvolumes).
   - Create the user **`asdf`** with a password, as administrator.
3. After the first boot:
   `sudo bootc switch ghcr.io/asdf123xyz/cosmic-bootc:latest && sudo reboot`
4. If Secure Boot is on: `sudo mokutil --import /usr/share/workstation/keys/mok.der`, reboot, choose *Enroll MOK*.
5. Check: `nvidia-smi`, `cat /proc/cmdline` (look for `preempt=full`), and
   `podman run --rm --device nvidia.com/gpu=all docker.io/nvidia/cuda:12.9.1-base-ubi9 nvidia-smi`.

(`just iso` can build a custom installer instead, but the official ISO plus `bootc switch` is less to maintain.)

## Booting Windows

`windows-grub-entry.service` adds a **Windows** entry to the GRUB menu on boot
(Fedora Atomic doesn't run os-prober). It lives in `/boot/grub2/user.cfg`,
chainloads Windows Boot Manager from the shared EFI partition, and keeps
anything else in that file. Fedora stays the default; to make Windows the
default, run `sudo grub2-editenv - set saved_entry=windows`.

## Updates and rollback

- `bootc-stage-updates.timer` downloads the newest image daily and stages it. It **never reboots for you**; the update applies on your next reboot.
- `sudo bootc upgrade --apply` updates and reboots now.
- `sudo bootc rollback` (or pick the previous entry in GRUB) goes back one image. `/etc` and `/var` (your home) are kept.
- `sudo bootc status` shows what's booted and staged.
- Fedora 46 later: bump `FEDORA_VERSION` in the workflow.

## Secure Boot

If Secure Boot is on, the NVIDIA module must be signed by a key your firmware
trusts. Run `just mok-gen` once, commit `keys/mok.der`, save `keys/MOK.priv`
in 1Password and as the `MOK_PRIVATE_KEY` repo secret, then enroll it (step 4).
The private key only exists inside the throwaway build stage. If you'd rather
turn Secure Boot off, skip all of this; the build warns and ships an unsigned
module.

## Things worth knowing before you go all in on Linux

- **Anti-cheat**: some multiplayer games (Valorant, many EA/Activision titles,
  Fortnite) block Linux entirely. Check your library on ProtonDB / areweanticheatyet.com.
- **Windows-only VST plugins** need yabridge + Wine on Linux. Results vary by
  plugin (vendor installers and license activation are the usual sticking
  points), so test yours early. The image can add Wine + yabridge (from the
  Audinux COPR): set `ENABLE_WINE_YABRIDGE=1` as a build arg. It's off by
  default because Wine is large. After that, `yabridgectl add
  ~/.wine/drive_c/Program\ Files/Common\ Files/VST3 && yabridgectl sync`.
- **Secure Boot** is optional. Without the `MOK_PRIVATE_KEY` secret the build
  ships an unsigned module, which needs Secure Boot off. Some anti-cheat games
  require Secure Boot, which is why the signing path exists.
- **Clock skew**: Windows keeps the hardware clock in local time and Linux in
  UTC. Fix once with `timedatectl set-local-rtc 1` on Linux, or set
  `RealTimeIsUniversal` in the Windows registry.
- **Backups**: `/var/home` is on btrfs. Consider snapshots (btrbk or snapper)
  plus an off-machine backup. The OS itself needs none: it's the image.
- **Proton prefixes** (`compatdata`) must live on a Linux filesystem, not NTFS.
  Symlink `steamapps/compatdata` into your Linux home.
