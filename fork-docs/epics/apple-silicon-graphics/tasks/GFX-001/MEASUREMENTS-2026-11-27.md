# GFX-001 offline GPU and memory comparison

[Task](README.md) · [Implementation](RENDERER-2026-11-27.md) · [Validation](../../VALIDATION.md)

Status: capped comparison measured; uncapped follow-up rejected because the
native trace contains no complete rendered frames. Human review found no
visible improvement over the comparison mode. No overall speedup is demonstrated.

## Question and scope

Compare the complete GPU workload and allocated Metal memory of the opt-in
MetalFX path with FSR 3.1 on the same synthetic scene and equal reconstruction
input/output sizes. Full-resolution TAA is a separate reference. This is a
bounded local experiment, not a claim about busy-grid or release performance.

## Configuration

Date: 2026-11-27. Implementation source: `8f41a5d61`, branch
`feat/gfx-001-metalfx`. The binary was built immediately before that local
commit from the same source, so its embedded version names the previous
commit with local edits. SHA-256:
`af428fc6327cc7848a11de14e5a1b2db693d3f64dd011f42d9ea60f94d884151`.

Apple M3 Max, 36 GiB unified memory; macOS 27.2.1 (26B131), Xcode 27.2
(27B52), Rust 1.100.0 and pinned wgpu 30.0.1. AC power is observed; the power
mode and desktop activity are not controlled. Default dev profile and the
task's default target/build gate. No compile or other task-owned demo runs
during sampling. Viewer and profiler children receive a minimal explicit
environment (ordinary path/home/temp/locale values and the listed test
overrides). Exploratory traces with a broader environment were retired and
are not the final comparison. Shared Preferences and the installed app are
untouched.

Launch-only configuration:

```text
AURORA_DEMO=1
AURORA_WINDOW_SIZE=1200,720
AURORA_RENDER_SCALE=100
AURORA_GRAPHICS_PRESET=high
AURORA_DEMO_TOD=5
AURORA_FSR_QUALITY=1
AURORA_RT_SHADOWS=0
AURORA_RT_LIGHTS=0
AURORA_RT_GI=0
AURORA_RT_REFLECTIONS=0
AURORA_TEXTURE_BUDGET_MB=2048
AURORA_FPS_LIMIT=60
AURORA_PROFILE=1
AURORA_DEMO_UI_FEATURE=off
AURORA_CAPTURE_FRAMES=700,2100
AURORA_CAPTURE_EXIT=1
MTL_DEBUG_LAYER=0
```

Default plaza and camera; no scripted movement. UI hides at frame 600.
Particles and avatars retain their real-time animation, so nearby runs are
similar workloads, not identical frames. FSR retains RCAS 0.8; native/TAA
retain general CAS 0.4. These are existing settings, not equal-sharpness
image-quality comparisons. Both reconstruction methods request Quality:
800×480 input, 1200×720 output. TAA renders at 1200×720. The logs must confirm
these effective sizes before any comparison is accepted.

## Method

Run order: full-resolution TAA (`AURORA_AA=5`), FSR Quality (`7`), MetalFX
Quality (`8`), then FSR Quality again (`7`). Processes run sequentially.

Wait for frame 700's capture and two additional seconds, then attach a
12-second Instruments Metal System Trace to that exact viewer PID:

```sh
xcrun xctrace record --template 'Metal System Trace' --time-limit 12s \
  --output .scratch/metalfx-bench-CASE.trace --attach VIEWER_PID
```

Export the trace's `metal-command-buffer-frame-assignment`,
`metal-gpu-intervals` and `metal-current-allocated-size` tables. Analyze only
that PID's command buffers. Keep frames with a present-bearing command buffer,
group active intervals by GPU frame, discard the first and last two such
frames, and compute their time union so parallel vertex/fragment/compute work is not counted twice. The GPU envelope
is the first active interval to the last interval of a frame, including gaps;
it is reported separately. Native reconstruction includes preparation,
native work and resolve where identifiable in the labels/command-buffer type.

Metal allocation observations use `MTLDevice.currentAllocatedSize` intervals
for that PID and the same steady trace range. Process RSS is sampled separately
and is not described as GPU memory. Zero RSS after process exit is excluded;
when it affected the raw minimum, only the observed maximum is reported.
Raw traces may include system metadata; only task-process aggregates belong in the versioned result.

The 60 FPS cap makes FPS unsuitable for a speedup claim. Rendered FPS and
presentation cadence are separate; input-to-display latency is unavailable.
Any missing trace quantity stays unavailable rather than being recorded as zero.

A follow-up removes the user FPS cap (`AURORA_FPS_LIMIT=0`): FSR, MetalFX,
then FSR again at the same Quality sizes. After frame 700, allow another
15 seconds of uninterrupted warmup, attach a two-second trace and stop only
that viewer after Instruments reports the recording window has ended. Exit
`-15` is intentional in these throughput runs, not a normal-exit/API-validation
result; the fourteen separate API-validation demos all exit 0. This follow-up
is short and cannot establish hitch frequency or worst-case latency.

## Observations

Capped comparison, rounded values. GPU time is the union of active intervals,
not the envelope or a sum of overlapping vertex/fragment/compute durations.
Metal allocation is the time-weighted `currentAllocatedSize` mean.

| Case | Input → output | Frames | GPU median / p95 (ms) | GPU standard deviation (ms) | Temporal-stage median (ms) | Metal allocated (MiB) | Complete GPU render frames/s |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TAA full resolution | 1200×720 → 1200×720 | 736 | 9.82 / 13.97 | 3.41 | 0.26 | 614.91 | 59.34 |
| FSR Quality A | 800×480 → 1200×720 | 730 | 9.43 / 14.16 | 2.92 | 4.43 | 598.55 | 59.15 |
| MetalFX Quality | 800×480 → 1200×720 | 722 | 10.73 / 13.57 | 3.60 | 1.12 | 618.66 | 58.29 |
| FSR Quality B | 800×480 → 1200×720 | 735 | 6.66 / 10.60 | 2.06 | 2.68 | 598.55 | 59.24 |

GPU-envelope p95 is 16.61 ms for TAA, 17.33/13.30 ms for FSR A/B, and
20.73 ms for MetalFX. It includes gaps between active intervals and is not
input latency.

The native temporal stage is cheaper in these observations, but the complete
GPU workload does **not** show an improvement. The repeated FSR median moves
from 9.43 to 6.66 ms under unchanged configuration, so a precise performance
ratio would be misleading. Clocks, thermal history and desktop activity were
not measured or controlled; a cause for the variation is not established.
The uncapped follow-up attempted to check throughput under sustained work,
but cannot supply a valid native comparison (see below).

MetalFX allocates about 20.11 MiB more Metal memory than FSR at these sizes.
Ranges within a trace are narrow: FSR 598.42–598.67 MiB, MetalFX
618.53–618.78 MiB and TAA 614.78–615.03 MiB. Observed process RSS maxima are
965.55 MiB (TAA), 1067.19/1079.08 MiB (FSR A/B), and 803.98 MiB (MetalFX).
RSS sampling also covers trace finalization until the viewer exits; it is
separate from the steady GPU interval. Metal allocations and process RSS can
overlap on unified memory and must not be added together.

The render rate is a finite-window estimate: the count of complete GPU frame
groups divided by their first-start/last-end interval. Every selected frame
has a present-bearing command buffer and actual rendering. Actual display
presentation rate and input-to-display latency are **unavailable**. The
one-second viewer counter measures loop iterations and is not substituted
for rendered FPS. Capped CPU loop means are 16.88–17.15 ms, including the
limiter; they are not GPU cost or latency.

### Rejected uncapped comparison

All three short traces were recorded, but the native trace has zero
present-bearing frames and zero final `post:post` fragment encoders. It
contains upload/journal work rather than complete scene frames. The log
corroborates `draws=0` while the frontend loop counter exceeds 5000: those
iterations are **not rendered FPS**. A counter/trace-numbering problem was
initially suspected; auditing the actual passes showed that rendering was
being skipped. No native throughput, GPU-per-render-frame, p95, display rate
or speedup is derived from this sample. The two FSR traces cannot replace a
missing paired native result.

The exact surface status is not logged on that existing renderer skip path;
occlusion or another unavailable-surface condition is possible, not proven.
The first uncapped run's RSS is also unavailable after the helper encountered
the deliberate process exit; its recorded GPU data is complete. The helper
was corrected for later runs. These are measurement limits, not additional
API-validation passes.

A separate uncapped demo was then launched for the human, with Preferences
visible and no profiler. It captures frames 700 and 2500, continues reporting
184 world draws with animated particles afterward, and shows readable native
controls. Human-led launches omit `AURORA_CAPTURE_EXIT` entirely: even `0`
enables automatic exit by presence. That is a liveness observation, not a replacement matched benchmark
or human acceptance. A controlled visible-window replay is still needed to
isolate the rejected sample's skip condition.

Raw artifacts and helpers are ignored under
`.scratch/metalfx-bench-*`, `metalfx-benchmark-clean-driver.log`,
`metalfx-benchmark-*`, `metalfx-uncapped-*`, `measure-metalfx*.py` and
`analyze-metalfx*.py`. GPU/frame/allocation XML and images are retained;
full trace bundles and broad metadata are retired after analysis. The retained
timing manifests contain only dates and the task process identity.

## Result and limitations

The capped observations do not demonstrate an overall performance benefit.
The uncapped follow-up is rejected, so throughput remains inconclusive.
Native allocation is about 20 MiB higher at the tested Quality sizes; lower
process RSS does not establish lower total unified-memory use.
Instrumentation, dev builds, the small synthetic workload, real-time
particles, default sharpening differences and uncontrolled desktop activity
limit generalization. A local mean does not establish worst-case latency,
quality or performance on a busy grid.

## Human acceptance

On 2026-11-27 the human reported no visible improvement over the comparison
mode in the offline demo. They asked to move reconstruction quality directly
below antialiasing and continue separately with GFX-003. This review does
not establish an image-quality benefit or record a grid check.

## Next step

GFX-001 remains experimental. If resumed, complete the wider visual matrix
and isolate the uncapped skipped-frame condition. GFX-002 remains unstarted.
The human selected GFX-003 as the next independent task.
