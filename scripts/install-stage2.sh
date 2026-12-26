#!/usr/bin/env bash
# Install the Stage 2 on this Mac's ESP the way update-m1n1 does on ALARM and
# Fedora: only when it changes, and as a trial when Stage 1 can run one.
# This script checks the ESP: it refuses, leaving it as it was, unless it is the
# mounted FAT partition this Mac booted from. Everything else is aurora-stage2
# install (stage2/nixos_stage2.py):
#
# - Which Stage 2, and for which file. Every Mac uses the combined m1n1/boot.bin
#   until aura has no monitor. Then a Mac that boots a Mach-O Stage 1 uses
#   m1n1/boot-ctxr.bin with only its board's device trees, and its m1n1/boot.bin
#   is never touched. aurora.stage2.board decides which Mac that is; without it
#   the live device tree does. Stage 1 is never written.
# - The write, with fedora-aurora's trial logic: with aura Stage 1 1.0.0b4 or
#   later it arms <name>.next as a one-shot aura-try trial that
#   aurora-stage2-commit makes live after a good boot; otherwise it replaces the
#   file and keeps the previous one as .old. Either way it first refuses an image
#   that does not match its recorded digest, and device trees whose DT ABI
#   generation a configuration GRUB lists cannot boot.
#
#   install-stage2.sh [--boot-file boot.bin|boot-ctxr.bin] STAGE2_DIR ESP_MOUNTPOINT [TOPLEVEL]
#
# --boot-file (aurora.stage2.bootFile) names the m1n1/ file the enrolled Stage 1
# loads when it is not the packaged one, such as an older Mach-O install that
# still loads boot.bin. The board's image is the same either way. boot-ctxr.bin
# needs a CTXR selection; aurora-stage2 refuses the name unless the file exists,
# Stage 1 trials (so the previous image stays live until the trial commits) and
# this boot shows Stage 1 loaded it.
#
# STAGE2_DIR is the checked build (modules/installed.nix): boot.bin, aura.bin and
# dtb-abi. With aura's monitor gone it also holds monitor-free and
# ctxr/boot-ctxr-<board>.bin. Each image has its .sha256. With
# aurora.stage2.board it holds board-compatible and selected/, a link named for
# the m1n1/ file to that board's image. TOPLEVEL is the configuration being
# installed.
set -euo pipefail

refuse() {
  echo "aurora-install-stage2: $*; the ESP Stage 2 was left unchanged" >&2
  exit 1
}

boot_file=''
boot_file_given=0
while [[ ${1:-} == --* ]]; do
  case $1 in
    --boot-file)
      [[ $# -ge 2 ]] || refuse '--boot-file needs a filename'
      boot_file=$2
      boot_file_given=1
      shift 2
      ;;
    --)
      shift
      break
      ;;
    *) refuse "unknown option $1" ;;
  esac
done
# Given at all, it must name one of the two files; empty is not the default.
if ((boot_file_given)); then
  case $boot_file in
    boot.bin|boot-ctxr.bin) ;;
    *) refuse "invalid Stage 2 boot filename: '$boot_file'" ;;
  esac
fi

source_dir=${1:-}
esp=${2:-}
toplevel=${3:-}
# Where the booted Stage 2 records the partition UUID of its ESP.
device_tree_chosen=${AURORA_DEVICE_TREE_CHOSEN:-/proc/device-tree/chosen}
device_tree_esp=${AURORA_DEVICE_TREE_ESP:-}

read_esp_value() {
  local path=$1 val=''
  [[ -f $path && -r $path ]] || return 1
  IFS= read -r -d '' val < "$path" || true
  val=${val#"${val%%[![:space:]]*}"}
  val=${val%"${val##*[![:space:]]}"}
  [[ -n $val ]] || return 1
  printf '%s\n' "${val,,}"
}

read_esp_uuid() {
  local val
  val=$(read_esp_value "$1") || return 1
  [[ $val =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]] || return 1
  printf '%s\n' "$val"
}

[[ -n $source_dir && -n $esp ]] || refuse 'usage: install-stage2.sh STAGE2_DIR ESP_MOUNTPOINT'

mountpoint -q "$esp" || refuse "$esp is not mounted"
# The last entry is the file system on top at the mount point.
[[ $(findmnt -n -o FSTYPE --mountpoint "$esp" | tail -n 1) == vfat ]] || refuse "$esp is not a FAT ESP"
device=$(findmnt -n -o SOURCE --mountpoint "$esp" | tail -n 1)
booted=''
have_dt_esp=0
if [[ -n $device_tree_esp ]]; then
  if [[ -r $device_tree_esp ]]; then
    have_dt_esp=1
    booted=$(read_esp_value "$device_tree_esp" || true)
  fi
else
  # LEGACY-ASAHI(2027-02-28): aura before the rename writes only the asahi, name.
  aurora_esp=$device_tree_chosen/aurora,efi-system-partition
  asahi_esp=$device_tree_chosen/asahi,efi-system-partition
  if [[ -r $aurora_esp || -r $asahi_esp ]]; then
    have_dt_esp=1
    booted=$(read_esp_uuid "$aurora_esp" || read_esp_uuid "$asahi_esp" || read_esp_value "$asahi_esp" || true)
  fi
fi
if (( have_dt_esp )); then
  mounted=$(lsblk -n -d -o PARTUUID "$device" | tr '[:upper:]' '[:lower:]')
  [[ -n $booted && $booted == "$mounted" ]] || refuse "$esp ($mounted) is not the ESP this Mac booted from ($booted)"
fi
[[ -d $esp/m1n1 ]] || refuse "$esp has no m1n1 directory"

# aurora-stage2 picks the file in the directory TARGET names.
export AURORA_STAGE2_DIR=$source_dir AURORA_TOPLEVEL=$toplevel
export TARGET=$esp/m1n1/boot.bin ESP_ROOT=$esp ESP_DEVICE=$device ESP_FSTYPE=vfat
helper_args=()
[[ -z $boot_file ]] || helper_args=(--boot-file "$boot_file")
exec "${AURORA_STAGE2_HELPER:-aurora-stage2}" "${helper_args[@]}" install
