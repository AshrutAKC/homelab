#!/usr/bin/env bash
# Let this laptop unlock its own disk at startup, using its TPM security chip.
# The chip gives out the key only if startup is exactly what you approved.
# Your passphrase always keeps working.
#
# This protects the disk less than typing a passphrase at every start. It was
# written for one ThinkPad running Ubuntu with GRUB and dracut, so read it and
# have a backup before you run it on anything else.
#
# First time, next to the laptop and plugged in:
#   sudo ./disk-unlock.sh prepare     then restart and type the passphrase
#   sudo ./disk-unlock.sh approve     then restart: it should unlock itself
#
# When an update has changed the startup files, restart, type the passphrase, then:
#   sudo ./disk-unlock.sh approve
#
# Any time:
#   ./disk-unlock.sh status           will the next restart need you?
#   sudo ./disk-unlock.sh remove      go back to the passphrase only
#   sudo ./disk-unlock.sh power-on    start by itself when power comes back
#
# If the laptop doesn't start after "prepare": tap Esc right after the Lenovo
# logo, choose "Advanced options", and pick the older kernel.
set -euo pipefail

# What the TPM checks: 4 = startup programs, 7 = Secure Boot settings,
# 8 = GRUB commands and kernel options, 9 = files GRUB loaded (kernel, initrd).
pcrs=(4 7 8 9)
pcr_dir=/sys/class/tpm/tpm0/pcr-sha256
approved=/var/lib/homelab-disk-unlock/approved-pcrs
header_backup=/boot/luks-header-backup.img
option=tpm2-device=auto
kernel=$(uname -r)

die() { echo "STOPPED: $*" >&2; exit 1; }
need_root() { [ "$EUID" -eq 0 ] || die "run this with sudo."; }
current_pcrs() { local i; for i in "${pcrs[@]}"; do echo "$i $(cat "$pcr_dir/$i")"; done; }

# Startup files that changed since the laptop started. The TPM has measured the
# old ones, so approving now would not match the next start.
changed_files() {
  local booted file
  booted=$(awk '/^btime/ {print $2}' /proc/stat)
  for file in /boot/vmlinuz /boot/initrd.img /boot/grub/grub.cfg \
    /boot/efi/EFI/ubuntu/shimx64.efi /boot/efi/EFI/ubuntu/grubx64.efi; do
    [ -e "$file" ] || continue
    [ "$(stat -Lc %Z "$file")" -le "$booted" ] || echo "$file"
  done
}

find_disk() {
  [ "$(grep -cvE '^[[:space:]]*(#|$)' /etc/crypttab)" -eq 1 ] ||
    die "/etc/crypttab should list exactly one disk."
  disk=$(awk '!/^[[:space:]]*(#|$)/ {print $2}' /etc/crypttab)
  disk=${disk/#UUID=/\/dev\/disk\/by-uuid\/}
  cryptsetup isLuks --type luks2 "$disk" || die "$disk is not a LUKS2 disk."
}

check_passphrase() {
  echo "Checking that your passphrase works (nothing is changed yet)."
  cryptsetup open --test-passphrase --disable-external-tokens "$disk" ||
    die "that passphrase did not unlock the disk."
}

rebuild_image() { update-initramfs -u -k "$kernel"; }

image_ready() {
  local image=/boot/initrd.img-$kernel files settings
  files=$(lsinitrd "$image") && settings=$(lsinitrd -f etc/crypttab "$image") || return 1
  [[ $settings == *"$option"* && $files == *libtss2-esys.so* && $files == *libtss2-tcti-device.so* ]]
}

prepare() {
  need_root
  find_disk
  ! grep -q 'tpm2-device=' /etc/crypttab || die "already prepared. Next step: approve."
  [ "$(readlink -f /boot/vmlinuz)" = "/boot/vmlinuz-$kernel" ] ||
    die "a newer kernel is installed. Restart first, then run this again."
  mokutil --sb-state | grep -q 'SecureBoot enabled' || die "Secure Boot is off."
  if current_pcrs | grep -qE ' 0+$'; then die "the TPM is not recording startup."; fi
  check_passphrase

  # /boot is outside the encrypted disk, so this copy is still readable if the
  # original is damaged. If you change your passphrase, delete it: the old
  # passphrase still opens this copy.
  [ -e "$header_backup" ] ||
    cryptsetup luksHeaderBackup "$disk" --header-backup-file "$header_backup"

  cp -p /etc/crypttab /etc/crypttab.before-tpm
  local settings
  settings=$(awk -v opt="$option" '/^[[:space:]]*(#|$)/ {print; next}
    {$4 = ($4 == "" ? opt : $4 "," opt); print}' /etc/crypttab)
  echo "$settings" > /etc/crypttab

  if ! rebuild_image || ! image_ready; then
    echo "The new startup image is missing something. Putting the old settings back." >&2
    cp -p /etc/crypttab.before-tpm /etc/crypttab
    rebuild_image || die "could not rebuild the startup image. Do NOT restart before fixing this."
    die "nothing was changed."
  fi
  echo
  echo "Prepared. Restart now and type your passphrase as usual."
  echo "Then run: sudo $0 approve"
}

approve() {
  need_root
  find_disk
  grep -q 'tpm2-device=' /etc/crypttab || die "run prepare first."
  local changed
  changed=$(changed_files)
  [ -z "$changed" ] ||
    die "these changed since the laptop started. Restart first, then run approve again:
$changed"

  echo "Type your disk passphrase to approve the way the laptop started this time."
  # The old approval is removed only after the new one has been saved.
  systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto \
    --tpm2-pcrs="$(IFS=+; echo "${pcrs[*]}")" "$disk"
  install -d -m 755 "$(dirname "$approved")"
  current_pcrs > "$approved"
  chmod 644 "$approved"
  echo
  status
}

status() {
  local changed
  changed=$(changed_files)
  if [ ! -e "$approved" ]; then
    echo "NEEDS YOU: automatic unlocking is not set up."
  elif [ -n "$changed" ]; then
    echo "NEEDS YOU: an update changed the startup files:"
    echo "$changed"
    echo "Restart next to the laptop, type the passphrase, then run approve."
  elif [ "$(current_pcrs)" != "$(cat "$approved")" ]; then
    echo "NEEDS YOU: this startup is different from the approved one."
    echo "If you know why (such as an update), run approve."
  else
    echo "OK: the next restart should unlock by itself."
    return 0
  fi
  return 1
}

remove() {
  need_root
  find_disk
  check_passphrase
  systemd-cryptenroll --wipe-slot=tpm2 "$disk"
  rm -f "$approved"
  sed -i -E "s/(,|[[:space:]]+)$option//" /etc/crypttab
  rebuild_image
  echo "Removed. Every restart needs the passphrase again."
}

power_on() {
  need_root
  local setting=/sys/class/firmware-attributes/thinklmi/attributes/OnByAcAttach/current_value
  echo "Before: $(cat "$setting")"
  echo Enable > "$setting"
  echo "Now: $(cat "$setting") (takes effect after a restart)"
  echo "The laptop will also turn on whenever you plug it in while it is off."
}

case ${1:-} in
  prepare | approve | status | remove) "$1" ;;
  power-on) power_on ;;
  *) sed -n '2,/^set -/{/^set -/d;s/^# \{0,1\}//;p}' "$0"; exit 2 ;;
esac
