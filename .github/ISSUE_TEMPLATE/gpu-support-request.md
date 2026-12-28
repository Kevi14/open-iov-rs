---
name: GPU compatibility report
about: Share a read-only host preflight or live guest test results on open-iov-rs
title: "[GPU] "
---

**GPU model & open-iov-rs revision**

- GPU model / PCI ID:
- open-iov-rs tag or commit:

**Read-only host preflight**

Paste the output of `bash scripts/probe-gpu.sh` (paste-safe: omits host PCI/BAR addresses).

```text

```

**Guest results (if tested)**

- Host firmware (`570.144` / `580.178.04`) & ReBAR status:
- Guest OS, NVIDIA driver version, and mdev profile (`pci-2g`, `pci-4g`, etc.):
- Workloads tested (`nvidia-smi`, CUDA, Vulkan, OpenGL, NVENC, multi-VM) & teardown (`WPR2_HI=0x00000000`):
- Relevant `dmesg | grep vgpu_rs` excerpts:
