// SPDX-License-Identifier: Dual MIT/GPL
/*
 * vgpu_rs_host_video.c - Opt-in Host Video Output (Option D) Phase 1 foundation.
 *
 * Compiled ONLY when `VGPU_HOST_VIDEO=1` (`vgpu_rs_host_video.ko`).
 * Even when compiled in, host video stays completely inert unless the operator
 * explicitly loads the module with `host_video=1` (runtime opt-in).
 *
 * Phase 1 implements:
 *   - Dual-gated compile-time + load-time opt-in (`host_video=0` default)
 *   - Verus-validated `host_vram_mb` sizing (`vgpu_host_video_validate_vram_v1`)
 *   - Dedicated, disjoint Verus `FbHeap` host display slice reservation using
 *     `VGPU_HV_VM_ID` (0xffff0001), scrubbed and cleanly released on unload
 *
 * Phase 2/3 will attach the virtual PCI root bridge (`8000:00:00.0`),
 * Verus-classified hybrid BAR0 (`vgpu_host_video_classify_bar0_page_v1` +
 * `vgpu_host_video_needs_4k_guard_v1`), hardirq MSI domain, and bounds-checked
 * display RPC forwarding (`vgpu_host_video_relocate_fb_v1` +
 * `vgpu_host_video_allow_disp_rpc_v1`) onto this reserved host slice.
 */

#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/slab.h>

#include "vgpu_rs_kmod.h"
#include "vgpu_rs_host_video.h"

static bool host_video;
module_param(host_video, bool, 0444);
MODULE_PARM_DESC(host_video, "Opt-in Host Video Output (Option D, experimental; default 0 = headless Option A)");

static unsigned int host_vram_mb = 256;
module_param(host_vram_mb, uint, 0444);
MODULE_PARM_DESC(host_vram_mb, "Host display VRAM slice size in MiB when host_video=1 (2 MiB aligned, >= 64, default 256)");

struct vgpu_hv_state {
	bool slice_live;
	struct vgpu_slice_handle slice;
	u64 vram_bytes;
};

int vgpu_hv_optin_init(struct vgpu_rs_dev *d)
{
	struct vgpu_hv_state *hv;
	u64 req_bytes, valid_bytes;
	int rc;

	if (!host_video)
		return 0;

	if (!d || !d->gsp_booted || !d->fbheap) {
		pr_err("vgpu_rs: host_video=1 requires boot_gsp=1 and an initialized discrete FbHeap\n");
		return -EOPNOTSUPP;
	}
	if (d->chip.memory_model == VGPU_MEM_MODEL_UNIFIED_0FB) {
		pr_err("vgpu_rs: host_video=1 is not supported on 0FB unified-memory profiles\n");
		return -EOPNOTSUPP;
	}

	req_bytes = (u64)host_vram_mb << 20;
	valid_bytes = vgpu_host_video_validate_vram_v1(req_bytes, d->usable_size);
	if (!valid_bytes) {
		pr_err("vgpu_rs: invalid host_vram_mb=%u (must be 2 MiB-aligned, >= 64 MiB, <= %llu MiB usable)\n",
		       host_vram_mb, d->usable_size >> 20);
		return -EINVAL;
	}

	hv = kzalloc(sizeof(*hv), GFP_KERNEL);
	if (!hv)
		return -ENOMEM;

	mutex_lock(&d->heap_lock);
	rc = vgpu_fbheap_alloc_slice(d->fbheap, VGPU_HV_VM_ID, 1ULL, valid_bytes, &hv->slice);
	mutex_unlock(&d->heap_lock);
	if (rc != VGPU_OK) {
		pr_err("vgpu_rs: failed to reserve %llu MiB Verus FbHeap host-video slice rc=%d\n",
		       valid_bytes >> 20, rc);
		kfree(hv);
		return -ENOSPC;
	}

	hv->slice_live = true;
	hv->vram_bytes = valid_bytes;
	d->hv = hv;

	pr_info("vgpu_rs: HOST_VIDEO Phase-1 opt-in ACTIVE: reserved Verus FbHeap host slice [0x%llx..0x%llx) (%llu MiB, owner=0x%x)\n",
		hv->slice.base, hv->slice.base + hv->slice.size,
		hv->vram_bytes >> 20, VGPU_HV_VM_ID);
	return 0;
}

void vgpu_hv_optin_exit(struct vgpu_rs_dev *d)
{
	struct vgpu_hv_state *hv;
	bool scrub_ok = false;

	if (!d || !d->hv)
		return;

	hv = d->hv;
	d->hv = NULL;

	if (hv->slice_live && d->fbheap) {
		bool can_scrub = !d->boot_leaked && d->gsp_booted &&
				 READ_ONCE(d->pf_stop_state) == VGPU_PF_STOP_RUNNING;
		struct vgpu_scrub_ticket tick;
		u64 fence = 0;
		u32 first = (u32)(hv->slice.base >> 21);
		u32 count = (u32)(hv->slice.size >> 21);
		bool scrub_started = false;

		mutex_lock(&d->heap_lock);
		(void)vgpu_fbheap_release_slice(d->fbheap, &hv->slice, can_scrub ? 1u : 0u);
		if (can_scrub &&
		    vgpu_fbheap_scrub_begin(d->fbheap, first, count, &tick) == VGPU_OK &&
		    vgpu_fbheap_scrub_submit(d->fbheap, &tick, &fence) == VGPU_OK)
			scrub_started = true;
		mutex_unlock(&d->heap_lock);

		if (scrub_started) {
			int zrc = vgpu_rs_phys_vram_zero(d, hv->slice.base, hv->slice.size);

			scrub_ok = (zrc == 0);
			mutex_lock(&d->heap_lock);
			(void)vgpu_fbheap_scrub_done(d->fbheap, &tick, fence,
						     scrub_ok ? 1u : 0u,
						     scrub_ok ? 1u : 0u);
			mutex_unlock(&d->heap_lock);
		}
		pr_info("vgpu_rs: HOST_VIDEO opt-in released host slice [0x%llx..0x%llx) (clean=%u)\n",
			hv->slice.base, hv->slice.base + hv->slice.size, scrub_ok ? 1u : 0u);
	}
	kfree(hv);
}
