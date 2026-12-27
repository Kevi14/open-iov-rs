# Read-Only GPU Preflight

Before unloading your host NVIDIA driver or loading `vgpu_rs`, you can gather a paste-safe PCI inventory from the repository root as a normal user:

```bash
bash scripts/probe-gpu.sh
```

To inspect a single GPU, pass its `lspci -Dnn` address (for example `bash scripts/probe-gpu.sh 0000:01:00.0`).

What `probe-gpu.sh` checks:
- Linux kernel version (checks the `>= 6.13` prerequisite)
- NVIDIA display controller PCI device ID, subsystem vendor/device IDs, and revision (skips audio functions)
- Currently bound kernel driver
- IOMMU group member count (when sysfs exposes `iommu_group/devices`)
- Assigned BAR0 and BAR1 sizes decoded from the kernel's PCI `resource` metadata table

It does **not** unbind drivers, access BAR0/BAR1 MMIO, require root, or print host PCI/BAR addresses to stdout. Compare your device ID against [`docs/SUPPORTED_GPUS.md`](SUPPORTED_GPUS.md) and attach the output when opening a GPU compatibility report.
