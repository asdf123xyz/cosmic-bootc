# Custom Fedora COSMIC bootc workstation image.
# Base: the official Fedora COSMIC Atomic image (already bootc-compatible).
ARG FEDORA_VERSION=45
ARG BASE_IMAGE=quay.io/fedora-ostree-desktops/cosmic-atomic

############################################################
# Stage 1: build the NVIDIA kernel module with akmods.
# This stage is thrown away. Only the resulting kmod RPM is
# carried into the final image, so the compiler toolchain,
# kernel-devel and the Secure Boot private key never ship.
############################################################
FROM ${BASE_IMAGE}:${FEDORA_VERSION} AS nvidia-kmod
COPY build_files /ctx
COPY keys /keys
RUN --mount=type=secret,id=mok_key \
    /ctx/build-nvidia-kmod.sh

############################################################
# Stage 2: the OS image.
############################################################
FROM ${BASE_IMAGE}:${FEDORA_VERSION}

# Set to 1 to add Wine + yabridge for Windows VST plugins .
ARG ENABLE_WINE_YABRIDGE=0

# Repo files, systemd units, kargs, sudoers, configs.
COPY system_files/ /
COPY keys/ /usr/share/workstation/keys/

RUN --mount=type=bind,from=nvidia-kmod,src=/out,dst=/tmp/kmod \
    --mount=type=bind,src=build_files,dst=/ctx \
    /ctx/build.sh

RUN bootc container lint
