#!/usr/bin/env bash
# Offline fixture tests for scripts/probe-gpu.sh (requires no physical GPU).
set -euo pipefail
cd "$(dirname "$0")"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. RTX 3090 display + audio function (audio must be excluded, addresses omitted).
mkdir -p "$tmp/sys/0000:01:00.0/iommu_group/devices/0000:01:00.0" \
         "$tmp/sys/0000:01:00.0/iommu_group/devices/0000:01:00.1" \
         "$tmp/sys/0000:01:00.1"
printf '0x10de\n' > "$tmp/sys/0000:01:00.0/vendor"
printf '0x030000\n' > "$tmp/sys/0000:01:00.0/class"
printf '0x2204\n' > "$tmp/sys/0000:01:00.0/device"
printf '0x1043\n' > "$tmp/sys/0000:01:00.0/subsystem_vendor"
printf '0x87d5\n' > "$tmp/sys/0000:01:00.0/subsystem_device"
printf '0xa1\n' > "$tmp/sys/0000:01:00.0/revision"
ln -s /sys/bus/pci/drivers/nvidia "$tmp/sys/0000:01:00.0/driver"
cat > "$tmp/sys/0000:01:00.0/resource" <<'EOF'
0x00000000b2000000 0x00000000b2ffffff 0x0000000000040200
0x0000020030000000 0x000002003fffffff 0x000000000014220c
EOF

printf '0x10de\n' > "$tmp/sys/0000:01:00.1/vendor"
printf '0x040300\n' > "$tmp/sys/0000:01:00.1/class"
printf '0x1aef\n' > "$tmp/sys/0000:01:00.1/device"

out="$(PCI_SYSFS_ROOT="$tmp/sys" KERNEL_RELEASE="7.0.14-25-pve" bash probe-gpu.sh)"
grep -Fq 'Kernel floor: meets >= 6.13' <<< "$out"
grep -Fq 'device: 0x2204' <<< "$out"
grep -Fq 'driver: nvidia' <<< "$out"
grep -Fq 'iommu_group_members: 2' <<< "$out"
grep -Fq 'BAR0 size (bytes): 16777216' <<< "$out"
grep -Fq 'BAR1 size (bytes): 268435456' <<< "$out"
! grep -Fq '0000:01:00.0' <<< "$out"
! grep -Fq '0x1aef' <<< "$out"
! grep -Fq 'b2000000' <<< "$out"

# 2. Below-6.13 kernel floor warning.
out_old="$(PCI_SYSFS_ROOT="$tmp/sys" KERNEL_RELEASE="6.8.0-45-generic" bash probe-gpu.sh 0000:01:00.0)"
grep -Fq 'Kernel floor: below 6.13' <<< "$out_old"

# 3. Invalid BDF rejected with exit 2.
if PCI_SYSFS_ROOT="$tmp/sys" KERNEL_RELEASE="7.0.0" bash probe-gpu.sh "bad-bdf" >/dev/null 2>&1; then
  echo "FAIL: invalid BDF should have exited non-zero" >&2
  exit 1
fi

echo "PASS: probe-gpu.sh fixtures"
