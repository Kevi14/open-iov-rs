# RTX 4060 (AD107): Windows and Linux guests near native speed

Community report for the desktop RTX 4060 (`10de:2882`), host firmware 570.144. The speed switches below are **off (or
at their slower value) by default**.

## Settings used

Load with `boot_gsp=1 rebar_bar1=0`, then set these in `/sys/module/vgpu_rs/parameters/` before starting a VM:

| Parameter | Value | What it does |
| :--- | :---: | :--- |
| `guest_compr` | 1 | Lets the guest use compressed video memory. The largest single gain. Read the note below. |
| `gsp_poll_us` | 20 | Notices finished work sooner (default 100) |
| `direct_lazy` | 1 | Does not scan the command segments of direct graphics channels |
| `intr_fast` | 1 | Serves the guest's interrupt registers inside KVM. Looks up a KVM function by name: experimental |
| `perf_boost_auto` | 1 | Keeps the highest P-state while a VM submits work |
| `vas_skip`, `vas_root_skip`, `vas_root_skip_ov` | 1 | Page-table sync visits only what was written |
| `pt_overlay_part`, `pt_range_carry`, `pt_path_entry` | 1 | Re-reads only the written part of a page table |
| `walk_gcopy`, `bar1_cache`, `bar1_mark`, `tokq_rl0_stable` | 1 | Avoids repeated reads and queries |
| `pad_fast`, `scan_skip`, `pb_fast` | 1 | Faster command scanning |
| `gpe_run` | 512 | Reads more ring entries at once |
| `wait_ce_ramfc` | 2 | Accepts finished copies sooner on direct channels |

`modinfo vgpu_rs` describes each one. Several accept `2`, which does the full work and counts what the fast path would
have missed.

## Compressed video memory (`guest_compr`)

The guest used to be told that memory compression is not supported, and compressible page kinds were replaced. The
RTX 4060 has a narrow memory bus and lost about 20% of its speed that way.

With `guest_compr=1` the kind the guest asked for is kept. This is limited on purpose:

- At start the module asks GSP-RM how the card manages compression tags. Only if it reports raw mode, where the hardware
  keys the tags by physical address, can the switch take effect (`guest_compr_hw_ok`).
- The tag field is always written as `1`, the value NVIDIA's open driver uses in this mode. The guest's value is ignored.
- The address, aperture and permission bits still come from the verified translation. A Kani harness checks this.
- GA102/AD10x page tables only. Set it while no VM is running: the guest driver reads the capability once.

`guest_compr_kept` counts the page-table entries that kept a compressible kind.

**Known issue, not fixed yet: do not use `guest_compr=1` with VMs that do not trust each other.** The wipe between two VMs
writes zeros to the memory but does not reset the compression tags. When a VM received an area another VM had used, 2 of
704 fresh 2 MiB blocks showed small patches of `0xffffffff` instead of zeros when read through a compressed mapping (seen
in two of two such swaps, never with `guest_compr=0`). Data written afterwards was always correct.
