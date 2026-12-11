# Secure Boot signing key (MOK)

Only needed if Secure Boot stays on. Generate once, on a trusted machine:

    just mok-gen

That writes:

- `keys/mok.der`: public certificate. Commit it. It ships in the image at
  `/usr/share/workstation/keys/mok.der` so you can enroll it.
- `keys/MOK.priv`: private key. **Never commit it.** Store it in 1Password,
  and add it as the `MOK_PRIVATE_KEY` GitHub Actions secret.

Enroll on the PC once (after the first boot of the image):

    sudo mokutil --import /usr/share/workstation/keys/mok.der
    # choose a one-time password, reboot, pick "Enroll MOK" in the blue screen
