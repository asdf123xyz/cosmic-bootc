#!/usr/bin/env bash
# Build the hands-off installer ISO: the official Fedora COSMIC Atomic ISO
# with install/ks.cfg embedded. Runs on any Linux (or WSL) with xorriso,
# curl and util-linux; CI runs this same script.
#
#   install/build-iso.sh                 # download (cached) + build
#   install/build-iso.sh path/to/fedora.iso
#
# Env: FEDORA_VERSION (45), TIMEZONE (UTC), CACHE (.cache),
#      EXTRA_ARGS: extra kernel args for the installer boot entries.
set -euo pipefail
cd "$(dirname "$0")/.."

FEDORA_VERSION="${FEDORA_VERSION:-45}"
TIMEZONE="${TIMEZONE:-UTC}"
CACHE="${CACHE:-.cache}"
# Keep nouveau/nova off the NVIDIA card during install: on new GPUs they can
# hang or blank the screen. The installed OS blacklists them too.
EXTRA_ARGS="${EXTRA_ARGS-rd.driver.blacklist=nouveau,nova_core modprobe.blacklist=nouveau,nova_core}"
OUT=out/cosmic-bootc-installer.iso

for t in xorriso curl fdisk sha256sum cmp; do
  command -v "$t" >/dev/null || { echo "missing tool: $t"; exit 1; }
done
mkdir -p "$CACHE" out

### 1. The original ISO (downloaded once, checksum-verified) ##################
iso_in="${1:-}"
if [ -z "$iso_in" ]; then
  base="https://dl.fedoraproject.org/pub/fedora/linux/releases/${FEDORA_VERSION}/COSMIC-Atomic/x86_64/iso"
  listing="$(curl -fsSL "$base/")"
  name="$(grep -oE 'href="[^"]+\.iso"' <<<"$listing" | cut -d'"' -f2 | sort -uV | tail -n1)"
  sums="$(grep -oE 'href="[^"]*CHECKSUM"' <<<"$listing" | cut -d'"' -f2 | sort -uV | tail -n1)"
  [ -n "$name" ] && [ -n "$sums" ] || { echo "ISO not found at $base/"; exit 1; }
  iso_in="$CACHE/$name"
  if [ ! -f "$iso_in" ]; then
    curl -fL --retry 3 -o "$iso_in.part" \
      "https://download.fedoraproject.org/pub/fedora/linux/releases/${FEDORA_VERSION}/COSMIC-Atomic/x86_64/iso/$name"
    mv "$iso_in.part" "$iso_in"
  fi
  curl -fsSL -o "$CACHE/$sums" "$base/$sums"
  (cd "$CACHE" && grep -F "($name)" "$sums" | sha256sum -c -)
fi
echo "Base ISO: $iso_in"

### 2. Kickstart and boot menus ###############################################
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
sed "s|^timezone UTC$|timezone $TIMEZONE|" install/ks.cfg > "$work/ks.cfg"

vol="$(xorriso -indev "$iso_in" -pvd_info 2>/dev/null | sed -n "s/^Volume Id *: *'\{0,1\}\([^']*\)'\{0,1\}$/\1/p")"
[ -n "$vol" ] || { echo "could not read the ISO volume ID"; exit 1; }
xorriso -osirrox on -indev "$iso_in" \
  -extract /boot/grub2/grub.cfg "$work/bios.cfg" \
  -extract /EFI/BOOT/grub.cfg   "$work/efi.cfg" 2>/dev/null
for f in "$work/bios.cfg" "$work/efi.cfg"; do
  chmod u+w "$f"
  sed -i -E "s#(inst\.stage2=[^ ]+)#\1 inst.ks=hd:LABEL=${vol}:/ks.cfg ${EXTRA_ARGS}#g" "$f"
  sed -i -E 's/^set default=.*/set default="0"/; s/^set timeout=.*/set timeout=5/' "$f"
  [ "$(grep -c 'inst.ks=' "$f")" -gt 0 ] || { echo "no boot entries patched in $f"; exit 1; }
done
echo "--- patched boot entry:"; grep -m1 'inst.ks=' "$work/efi.cfg"

### 3. Rebuild, replaying the original boot layout exactly ####################
rm -f "$OUT"
xorriso -indev "$iso_in" -outdev "$OUT" \
  -boot_image any replay -padding 0 \
  -map "$work/ks.cfg"   /ks.cfg \
  -map "$work/bios.cfg" /boot/grub2/grub.cfg \
  -map "$work/efi.cfg"  /EFI/BOOT/grub.cfg 2>&1 | grep -E 'FAILURE|SORRY|WARNING' || true

# xorriso leaves zero sectors after the backup GPT; trim so the image ends
# where the GPT says it does.
last="$(xorriso -indev "$OUT" -report_system_area plain 2>/dev/null | awk '/GPT lba range/ {print $NF}')"
want=$(( (last + 1) * 512 )); have=$(stat -c %s "$OUT")
if [ "$have" -gt "$want" ]; then
  cmp -n $((have - want)) <(tail -c $((have - want)) "$OUT") /dev/zero
  truncate -s "$want" "$OUT"
fi

### 4. Check the boot layout matches the original #############################
esp()  { fdisk -l -o Sectors,Type "$1" 2>/dev/null | awk '/EFI System/ {print $1}'; }
uefi() { xorriso -indev "$1" -report_el_torito plain 2>/dev/null | awk '$7=="UEFI" {print $12}'; }
[ -n "$(esp "$iso_in")" ] && [ "$(esp "$iso_in")" = "$(esp "$OUT")" ] || { echo "EFI partition differs"; exit 1; }
[ "$(uefi "$iso_in")" = "$(uefi "$OUT")" ] || { echo "UEFI El Torito image differs"; exit 1; }
if fdisk -l "$OUT" 2>&1 | grep -qi 'backup GPT table is not on the end'; then echo "GPT backup misplaced"; exit 1; fi

(cd out && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")
ls -lh "$OUT"
echo "Built $OUT"
