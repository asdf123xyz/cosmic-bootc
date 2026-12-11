image := env("IMAGE", "ghcr.io/asdf123xyz/cosmic-bootc")
fedora := "45"

# Build the image locally (signs the NVIDIA module if keys/MOK.priv exists).
build:
    #!/usr/bin/bash
    set -euo pipefail
    secret=()
    [[ -f keys/MOK.priv ]] && secret=(--secret id=mok_key,src=keys/MOK.priv)
    sudo podman build "${secret[@]}" --build-arg FEDORA_VERSION={{fedora}} \
      -t {{image}}:dev .

# Generate the Secure Boot Machine Owner Key pair.
mok-gen:
    openssl req -new -x509 -newkey rsa:2048 -nodes -days 36500 -sha256 \
      -subj "/CN=cosmic-bootc akmods signing key/" \
      -keyout keys/MOK.priv -outform DER -out keys/mok.der
    chmod 600 keys/MOK.priv

# Optional: build an installer ISO from the local image.
iso:
    mkdir -p output
    sudo podman run --rm -it --privileged --pull=newer \
      --security-opt label=type:unconfined_t \
      -v ./output:/output -v /var/lib/containers/storage:/var/lib/containers/storage \
      quay.io/centos-bootc/bootc-image-builder:latest \
      --type anaconda-iso --use-librepo=True {{image}}:dev
