#!/usr/bin/env bash
# Read-only, paste-safe Linux PCI inventory for open-iov-rs GPU preflight.
# Reads only PCI sysfs metadata (no MMIO, no driver unbind, no root required)
# and omits host PCI/BAR addresses from stdout.
set -euo pipefail

root="${PCI_SYSFS_ROOT:-/sys/bus/pci/devices}"
release="${KERNEL_RELEASE:-$(uname -r)}"
filter="${1:-}"

if [[ ! "$release" =~ ^[0-9]+\.[0-9]+[[:alnum:].+_-]*$ ]]; then
  printf 'error: invalid kernel release string: %s\n' "$release" >&2
  exit 2
fi
if [[ ! -d "$root" ]]; then
  printf 'error: PCI sysfs directory unavailable: %s\n' "$root" >&2
  exit 2
fi
if [[ -n "$filter" && ! "$filter" =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
  printf 'error: expected PCI BDF in domain:bus:device.function form (e.g. 0000:01:00.0)\n' >&2
  exit 2
fi
to_lower() {
  printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

filter="$(to_lower "$filter")"

printf 'Kernel: %s\n' "$release"
if [[ "$release" =~ ^([0-9]+)\.([0-9]+) ]] &&
   (( 10#${BASH_REMATCH[1]} < 6 || (10#${BASH_REMATCH[1]} == 6 && 10#${BASH_REMATCH[2]} < 13) )); then
  printf 'Kernel floor: below 6.13 (open-iov-rs requires Linux >= 6.13)\n'
else
  printf 'Kernel floor: meets >= 6.13\n'
fi

print_bar_sizes() {
  local table="$1" bar=0 start end flags size
  [[ -r "$table" ]] || return 0
  while read -r start end flags; do
    size="unknown"
    if [[ "$start" =~ ^0x[0-7][[:xdigit:]]{15}$ && "$end" =~ ^0x[0-7][[:xdigit:]]{15}$ ]] &&
       (( start != 0 && end >= start && end - start < 9223372036854775807 )); then
      size=$(( end - start + 1 ))
    fi
    printf '  BAR%d size (bytes): %s\n' "$bar" "$size"
    bar=$(( bar + 1 ))
    (( bar < 2 )) || break
  done < "$table"
}

found=0
for dev in "$root"/*; do
  [[ -d "$dev" ]] || continue
  base="${dev##*/}"
  if [[ -n "$filter" && "$(to_lower "$base")" != "$filter" ]]; then
    continue
  fi
  [[ -r "$dev/vendor" && -r "$dev/class" ]] || continue
  read -r vendor < "$dev/vendor"
  read -r class < "$dev/class"
  vendor="$(to_lower "$vendor")"
  class="$(to_lower "$class")"
  [[ "$vendor" == "0x10de" && "$class" == 0x03* ]] || continue

  found=$(( found + 1 ))
  printf '\nNVIDIA display controller #%d\n' "$found"
  for field in device subsystem_vendor subsystem_device revision; do
    val="unknown"
    if [[ -r "$dev/$field" ]]; then
      read -r raw < "$dev/$field"
      [[ "$raw" =~ ^0x[[:xdigit:]]{2,4}$ ]] && val="$(to_lower "$raw")"
    fi
    printf '  %s: %s\n' "$field" "$val"
  done

  drv="none"
  if [[ -L "$dev/driver" ]]; then
    drv_link="$(readlink "$dev/driver" || true)"
    [[ -n "$drv_link" ]] && drv="${drv_link##*/}"
  fi
  printf '  driver: %s\n' "$drv"

  iommu_cnt="unknown"
  if [[ -d "$dev/iommu_group/devices" ]]; then
    shopt -s nullglob
    grp_devs=("$dev/iommu_group/devices"/*)
    shopt -u nullglob
    iommu_cnt="${#grp_devs[@]}"
  fi
  printf '  iommu_group_members: %s\n' "$iommu_cnt"

  print_bar_sizes "$dev/resource"
done

if (( found == 0 )); then
  printf '\nNo matching NVIDIA display controllers found.\n'
fi
