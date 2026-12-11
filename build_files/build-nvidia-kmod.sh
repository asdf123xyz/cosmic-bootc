#!/usr/bin/bash
# Builds kmod-nvidia for the image's kernel. Runs in a throwaway stage.
set -euxo pipefail

FEDORA="$(rpm -E %fedora)"
KVER="$(ls /usr/lib/modules | sort -V | tail -n1)"

dnf -y install \
  "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA}.noarch.rpm" \
  "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA}.noarch.rpm"

dnf -y install "kernel-devel-${KVER}" akmods rpm-build
# akmod-nvidia's %post tries to build as root and fails the transaction in a
# container, so skip its scripts and run the build ourselves below.
dnf -y install --setopt=tsflags=noscripts akmod-nvidia

# Build NVIDIA's open kernel modules: required for RTX 50xx (Blackwell) and
# supported on Turing (RTX 20xx) and newer.
echo '%_with_kmod_nvidia_open 1' > /etc/rpm/macros.nvidia-kmod

# Secure Boot: sign the module with our MOK if the key was passed as a build
# secret. The public half (keys/mok.der) is committed; the private half never is.
if [[ -s /run/secrets/mok_key && -s /keys/mok.der ]]; then
  install -Dm0640 -g akmods /run/secrets/mok_key /etc/pki/akmods/private/private_key.priv
  install -Dm0644 /keys/mok.der /etc/pki/akmods/certs/public_key.der
  SIGNED=1
else
  echo "WARNING: no MOK key given, module will be unsigned (Secure Boot must be off)"
  SIGNED=0
fi

# akmodsbuild refuses to run as root, so build as the akmods user.
build=/tmp/kmod-build
install -d -o akmods -g akmods "$build"
srpm="$(ls /usr/src/akmods/nvidia-kmod-*.src.rpm | sort -V | tail -n1)"
runuser -u akmods -- env HOME="$build" \
  akmodsbuild --kernels "${KVER}" --outputdir "$build" "$srpm"

mkdir -p /out
cp "$build"/kmod-nvidia-"${KVER}"-*.rpm /out/

# Sanity checks: the module exists, and is signed if we meant to sign it.
tmp="$(mktemp -d)"
( cd "$tmp" && rpm2cpio /out/kmod-nvidia-*.rpm | cpio -idm --quiet )
ko="$(find "$tmp" -name 'nvidia.ko*' | head -n1)"
test -n "$ko"
if [[ "$SIGNED" == 1 ]]; then
  [[ "$ko" == *.xz ]] && xz -d "$ko" && ko="${ko%.xz}"
  modinfo -F signer "$ko" | grep -q . || { echo "module is not signed"; exit 1; }
fi

rm -f /etc/pki/akmods/private/private_key.priv
