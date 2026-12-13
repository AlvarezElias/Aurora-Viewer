# GFX-001 · Reusing MetalFX during outfit previews

2026-12-13 · Local experiment on the personal branch. Human acceptance pending.

## Question and scope

Can the studio keep refreshing its thumbnail at rest without repeatedly
paying for MetalFX setup? The [previous change](OUTFIT-STUDIO-2026-12-03.md)
deferred captures while the camera moved. It still recreated both contexts
for each capture. The target here was one initialization per size and no
recurring 100 ms frames after the camera stops.

The renderer keeps one spare context for a standalone 256 × 256 snapshot
without HUDs or UI. This includes other snapshots with the same shape.
On entry it sets aside the window context. On exit it keeps the small one
instead. Both drop their scene bindings and reset temporal history before
reuse. The input and display sizes must match. A new scene supplies fresh
colour, depth, motion and opaque inputs. The original queue orders the work,
and submission callbacks retain native resources until completion. No new
wait, readback or change to the portrait timer is involved.

The active context's original wgpu allocation delta is included again when
it is reused. The spare is fixed overhead, outside the active per-pixel
estimate. At 256 × 256 its four input formats total 17 bytes per pixel and
the output, resolve and depth total 20 more, or 2.31 MiB before exposure,
alignment, uniforms and native scaler resources. The full window context is
also live during a thumbnail. The wgpu counters returned zero on this Mac.
Use the independent Metal device usage samples below for actual allocation.

## Configuration and method

Apple M3 Max, 36 GiB, macOS 27.2.1 (26B131), Rust 1.100.0, dev profile.
Run the preserved portrait test bundle from the work behind `b09b287bb`
(its pre-commit version label is `1de8986f7`), then the same branch with
this patch, then FSR on the patched binary. Use fresh isolated demo homes,
one process at a time, a unique automation title and these launch options.

```sh
RUST_LOG=warn,aurora_render=info,aurora_viewer=info \
AURORA_DEMO=1 AURORA_DEMO_MEDIA_PACK=declined AURORA_PROFILE=1 \
AURORA_GRAPHICS_PRESET=high AURORA_WINDOW_SIZE=1920,1080 \
AURORA_AA=8 AURORA_FSR_QUALITY=1 AURORA_FPS_LIMIT=60 \
AURORA_DEMO_APPEARANCE=portrait AURORA_DEMO_CAMERA=drift,960,760,100 \
AURORA_CAPTURE_FRAMES=900,1200,1800 AURORA_CAPTURE_EXIT=1 \
AURORA_CAPTURE="$PWD/.scratch/studio.png" \
target/debug/aurora-viewer --title "Test gfx-001-reuse [AUTOMATION - DO NOT TOUCH]" --language en
```

Use AA 7 for FSR. Each run warms up through frame 600. Split at the
camera release marker (1201) and stop at frame 1800. Drop the first
per-second summary in each interval because it straddles the boundary.
FPS and peaks are medians of the remaining per-second FPS and maximum
frame times. The worst frame is the largest of those maxima. Frame
histograms truncate to whole milliseconds and group all values ≥99 ms
together. No interpolation. GPU execution time, separately presented FPS,
input latency and power mode were unavailable.

## Observations

All three runs logged 1280 × 720 to 1920 × 1080, Immediate presentation,
VSync off, 120 Hz and a 60 FPS limit. Each row is one run segment.

| Method | Camera | Periods | Frames | FPS | Median peak ms | Worst ms | Frames ≥99 ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous MetalFX | Moving | 11 | 581 | 51.7 | 153.04 | 270.17 | 9 |
| Reused MetalFX | Moving | 9 | 537 | 59.9 | 16.72 | 70.28 | 0 |
| FSR | Moving | 9 | 539 | 59.5 | 24.84 | 39.72 | 0 |
| Previous MetalFX | Still | 10 | 522 | 51.8 | 152.82 | 160.70 | 10 |
| Reused MetalFX | Still | 9 | 540 | 59.9 | 16.73 | 16.75 | 0 |
| FSR | Still | 9 | 540 | 59.5 | 24.65 | 25.75 | 0 |

Every segment had both median and p95 in the 16 to 17 ms histogram bin.
The recurring hitch affected fewer than 5% of frames. Whole-run MetalFX
initializations fell from 43 for 21 snapshots to 2 for 20 snapshots. The
70.28 ms frame was in the first thumbnail interval. The ten-second Metal
usage samples were 811/815/815 MiB before, 811/822/822 after and
765/769/769 with FSR. The observed 7 MiB increase is a sparse process
measurement, with no peak or per-resource attribution.

Frame 1800 shows the live checkerboard and populated preview in both
MetalFX captures. Both show only the lower body at this camera distance
despite the Full body selection. This test cannot validate portrait framing
or fine facial detail. Logs and captures are local under
`.scratch/reuse-clean-{base,metal,fsr}/`. Earlier runs with a media prompt
are excluded. The scripted drift produced ten captures during motion in
each run, so the five from the earlier study are not a stable baseline.

## Result and next steps

Repeated stalls disappeared in this capped demo. The initial allocation
remains visible. These runs do not establish an uncapped throughput advantage.
Local `scripts/check.ps1` passed with 12,675 tests passed and 64 ignored,
including the new check for thumbnail eligibility.

Human acceptance pending. In the same busy scene compare Quality in the
same patched binary with FSR and MetalFX. Open the outfit portrait with the
background removed, rotate, stop for ten seconds and check for periodic
stalls, stale previews and flashes. Check full-body framing separately.
Repeat in borderless full screen and log actual sizes, refresh, cap and
present mode. Use a normal window for this comparison because automated
capture and forced sizes suppress the viewer's fullscreen toggle.

## Personal develop integration · 2026-12-13

Merge `5ae0c8821` preserves both `d54275648` and `feac3f050`.
The integrated dev build passed `scripts/check.ps1` on macOS (13,381
passed, 0 failed, 70 ignored). The same portrait recipe produced 20
thumbnails with two native scaler initializations. The median FPS was
59.9 in both segments. Worst frames were 68.40 ms moving and 16.78 ms
stationary. Frame 1800 still shows the populated thumbnail and the same
lower-body crop. This is a smoke check with no fresh unpatched control.

A separate offline run replaced the portrait and drift options with
`AURORA_DEMO_AA_SWITCH=600:7,750:10,900:5,1050:10`. The log confirms
FSR, MetalFX, TAA and MetalFX again. Switch 10 selects AA 8 while
switches 8 and 9 still control frame generation. Local artifacts are in
`.scratch/reuse-integrated/` and `.scratch/reuse-switch/` in the develop
worktree. Windows, Linux, human grid acceptance, framing and fullscreen
comparison remain unverified. See the [official implementation review](UPSTREAM.md).
