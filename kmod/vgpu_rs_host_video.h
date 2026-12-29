/* SPDX-License-Identifier: Dual MIT/GPL */
/*
 * Dual-gated opt-in Host Video Output (Option D) hooks.
 *
 * Compiled ONLY into the separate `vgpu_rs_host_video.ko` artifact when Kbuild
 * is invoked with `VGPU_HOST_VIDEO=1`. In default production `vgpu_rs.ko`
 * builds (Option A default), every helper below expands to a trivial no-op
 * inline so ZERO host-video C code, module parameters, kprobe/kmmio imports,
 * or strings exist in the production ELF (enforced by `make elf-audit`).
 */
#ifndef VGPU_RS_HOST_VIDEO_H
#define VGPU_RS_HOST_VIDEO_H

struct vgpu_rs_dev;

#ifdef VGPU_HOST_VIDEO

struct vgpu_hv_state;

int vgpu_hv_optin_init(struct vgpu_rs_dev *d);
void vgpu_hv_optin_exit(struct vgpu_rs_dev *d);

#else /* Default Option A production build: ZERO host-video code or symbols */

static inline int vgpu_hv_optin_init(struct vgpu_rs_dev *d)
{
	(void)d;
	return 0;
}

static inline void vgpu_hv_optin_exit(struct vgpu_rs_dev *d)
{
	(void)d;
}

#endif /* VGPU_HOST_VIDEO */

#endif /* VGPU_RS_HOST_VIDEO_H */
