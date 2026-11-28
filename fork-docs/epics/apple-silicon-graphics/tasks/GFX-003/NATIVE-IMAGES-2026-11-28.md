# GFX-003 native still-image comparison — 2026-11-28

[Task](README.md) · [Source experiment](EXPERIMENT-2026-11-28.md) · [Capability probe](NATIVE-PROBE-2026-11-28.md)

Status: bounded static quality measurement, with a negative candidate result.
The native scaler encoded and completed 33 frames at 1× under Metal API
validation. It did not beat the existing filter. No viewer integration,
interactive timing/memory result, live motion validation or human acceptance.

## Scope and collaboration

Work remains on `codex/gfx-003-denoising-study`, based on personal develop
`af30a897d`, with source experiment `f57dcb99d` and native capability probe
`f69e7dc17`. The separate local commit `a038f72d2` fixes the two camera-test
label ownership errors that previously stopped Clippy. It reuses only the
applicable two hunks of local GFX-001 commit `80e4f177a`: borrow the formatted
lens label from a named String, and own the default label in the String-valued
match. These are test-only changes, not a camera behaviour change.

Both remotes were refreshed before editing. The controls branch still lacked
those fixes; official upstream main was `e8d8a577f`. The controls chat was
notified of the reuse, without editing its worktree or branch. Related
upstream #4538 remained open, at `2e31c1ea6b1969aaf92929ff4017de37acdbe58b`;
its production guide path is not imported or duplicated in the viewer here.
No baseline merge, push, develop integration, PR or installed app change.

## Configuration and method

- Host: Apple M3 Max, 30 GPU cores, 36 GiB physical memory, macOS 27.2.1.
  AC power was observed; `pmset` reported raw AC `powermode 1` and battery
  `powermode 0`. These values are recorded without inferring clock speeds.
  Other GPU load and thermal state were not controlled or measured.
- Rust 1.100.0, unchanged pinned dependencies, default dev profile and normal
  shared build gate. Apple Swift 6.4.2 uses SDK 27.2 with warnings as errors.
  No model, library or package is downloaded or installed by the experiment.
- The original fixed 640 × 360 camera, 55° FOV, near 0.1, reverse-Z, no jitter,
  no scaling, no TAA/FSR, no postprocessing and no scene-output feedback.
- `ssil_study --material-probes` adds three opaque boxes: metallic, procedural
  normal/roughness detail, and clean emissive. Floor, red/green walls and white
  receiver remain. All seven surfaces are visible. The original mode remains
  byte-identical in its five saved HDR images to the previous source run.
- Geometry, material evaluation and visibility are shared by the synthetic
  radiance and guide shader entry points. They are **not** Aurora's complete
  PBR/material or normal-map implementation. The procedural probe exercises
  guide detail without reading any asset, cache or user setting.
- Raw: existing fixed-phase two-slice/two-step SSIL. Control: exactly those
  samples through the six existing light-filter passes. Reference: the same
  frozen source, 64/128 independent phases with nine slices/three steps.
- All three HDR composites use `source + diffuse_albedo * SSIL`. Source
  contains a fixed diffuse/direct term, a simple noise-free Schlick-Fresnel
  specular term weighted by linear roughness, and emission. Metallic diffuse
  is zero. SSIL is multiplied by albedo once. This is a synthetic composition,
  not isolated irradiance passed as a final shaded image.
- A file transfer carries synthetic float data from wgpu into the standalone
  Swift harness. CPU composition, GPU waits and readbacks are intentionally
  offline. This provides **no evidence of live wgpu/native interoperability**
  or acceptable per-frame overhead. No production renderer path is added.
- `--inspect-only` validates and writes every guide/HDR view before any native
  device/scaler creation. After numerical and visual inspection passed,
  `--encode` revalidated them and uploaded native private/tracked textures.
  Required usage comes from the created scaler. A 1×1 R16F exposure of 1,
  pre-exposure 1, reverse depth, pixel motion scales 1 and the exported
  world-to-view/view-to-clip matrices are assigned explicitly.
- One fixed raw HDR is submitted for 32 still frames. Frames 1, 8 and 32 are
  saved. Frame 33 resets history; it reproduces frame 1 exactly. This is a
  fixed-pattern, zero-jitter still test, **not** temporally independent noisy
  sampling, a camera-motion sequence or a temporal-quality benchmark.
- Both the new material fixture and original fixture ran with native Metal
  API validation. The material run's 32 saved files, including guides, source,
  reference and manifest, match its ordinary run byte for byte. The native
  scaler also ran with validation enabled; all command buffers completed.
  A second run of the final harness reproduced frames 1/8/32/33 and both
  JSON reports byte for byte (33 completed frames in each run).

The native input contract follows the installed MetalFX SDK header and
[Apple's integration guidance](https://developer.apple.com/videos/play/wwdc2025/211/):
signed world normals, noise-free diffuse/specular albedo, linear roughness,
composed linear colour, matching depth/motion. The specular guide is the
fixture's explicit Fresnel approximation; it is not a general export for
Aurora's legacy/PBR materials. Optional masks, secondary hit distance and
transparency inputs are disabled.

## Guide checks and inspection

All floats are finite; normal/depth/source visibility agrees. The real
Depth32Float buffer is read and uploaded as R32F, preserving its values;
the half-float guide's depth is only a diagnostic cross-check. The native
normal input is signed XYZ, not packed octahedral XY or a bent normal.

| Check | Observed |
| --- | --- |
| Visible pixels: floor / red / green / receiver | 17,826 / 18,423 / 18,115 / 2,516 |
| Visible pixels: metal / procedural detail / emissive | 2,642 / 1,910 / 900 |
| Maximum normal unit-length error after half conversion | 0.00052321 |
| Maximum decoded packed-normal versus signed-guide distance | 0.00173419 |
| Maximum reverse-depth error against independent CPU box/ray geometry | 3.54e-8 |
| Maximum matrix depth roundtrip error | 7.45e-9 |
| Procedural linear roughness levels after half conversion | 0.349854 and 0.849609 |
| Metal diffuse / linear roughness | zero / 0.199951 (intended 0.2) |
| Maximum procedural normal tilt from nearest axis | 0.0424805 |
| Actual motion input | zero everywhere, matching the frozen transforms |
| UV current-minus-previous to native pixel previous-minus-current arithmetic control | (+10/W, +10/H) becomes (−10, −10) pixels |
| Corrupted signed normal supplied with `--encode` | exit 1, rejected before native creation/encoding |

`native-images/input-inspection.png` was visually examined: floor/world axes,
opposite wall normals and matching visibility are consistent; the metal is
black in diffuse and coloured in specular; procedural normal stripes and
roughness squares are visible; the emissive appears above linear 1 in HDR;
static motion is neutral grey. Source, raw/filter/reference composites use
one shared camera and display transform. Depth is displayed with a fixed ×50
multiplier and clipping, while checks use its unscaled floats. Normal debug
RGB maps signed values into 0..1; its grey background is only a debug mapping.
The actual background guide is zero with invalid visibility.

The motion arithmetic control does not validate moving-object, camera,
deformation or disocclusion vectors. Those remain open before any live use.

## Measured quality

Linear RGB RMSE uses visible pixels; receiver means floor plus white box.
Clean probes mean metal plus emissive, which receive zero SSIL in this
composition. Edges are visible pixels next to another material/background;
procedural-probe and background errors are reported separately. The reference
is a converged screen-space estimator, not physical ground truth.

| Image | All visible RMSE | Receiver RMSE | Clean probes RMSE | Edge RMSE |
| --- | --- | --- | --- | --- |
| Raw composite | 0.02135990 | Not separately recorded | 0 by construction | Not separately recorded |
| Existing six-pass filter composite | 0.01296746 | 0.01666182 | 0 | 0.03609664 |
| Native frame 1 | 0.04056130 | 0.05222733 | 0.07507096 | 0.18389823 |
| Native frame 8 | 0.02060648 | 0.02757550 | 0.02484753 | 0.07359164 |
| Native frame 32 | 0.01920510 | 0.02548611 | 0.02120972 | 0.06415541 |

The composed 64→128 reference delta is 0.00024294, 1.14% of raw error and
below the 10% convergence limit. Native frame 32 has **48.10% more** visible
RMSE and **52.96% more** receiver RMSE than the current filter. Its procedural
probe RMSE is 0.02493310 versus 0.02463807 for the filter. Background RMSE is
0.00031736 versus zero. History-reset RMSE versus frame 1 is exactly zero.

Visual inspection of `native-images/native-comparison.png` confirms less
fine grain than raw, with softened silhouettes/contact detail and changed
clean surfaces. The first frame is especially soft; history improves it,
but frame 32 still does not match the reference better than the current
filter. Pixel crops enlarged 2× with nearest-neighbour sampling and the HDR data
support the numeric result.

The reference and baseline composites are computed in float32; native input
and output are RGBA16F. An additional rounding control gives filtered
half-roundtrip RMSE 0.00008824 and filtered-half versus
reference RMSE 0.01296729; raw half-roundtrip
RMSE is 0.00006532. This precision difference is too small
to explain the candidate's error gap and does not change the decision.

The quality gate fails: the pilot requires at least 10% better error than
the current filter with no clean-region degradation. No GPU timing or
interactive memory benchmark is warranted for this candidate configuration.
The diffuse-bounce-only energy gate is **not measured** by mean composite
colour: direct/specular/emissive terms must not be mistaken for bounce energy.

This rejects the tested static configuration, not MetalFX generally. The
correlated fixed SSIL pattern, zero jitter, synthetic BRDF and limited fixture
remain material evidence limits. A different temporal sampling/input design
would require a separate controlled experiment, not an assertion that this
negative result proves all integrations fail. Keep the current filter.

## Reproduction and checks

Commands and file conventions are in
[TESTING.md](../../../../../docs/TESTING.md#native-denoised-scaler-image-study).
The Swift harness is
[metalfx-denoising-study.swift](../../../../../scripts/metalfx-denoising-study.swift).
It refuses unsupported devices, invalid dimensions/conventions, nonfinite
inputs and failed guide/reference checks, and fails on command-buffer errors.
The older capability probe retains its forced-unsupported control. This
standalone refusal is not an implemented viewer fallback.

The controls-fix `scripts/check.ps1` passed: PowerShell scripts (parser 7 on
this Mac; Windows 5.1 remains CI), all 66 hook cases, cleanup checks, format,
workspace Clippy and 11,553 tests; zero failed, 62 ignored. The final experiment
`native-images-final-check-2026-11-28.log` also passed with the same totals,
formatting, scripts and workspace Clippy. Native Swift compilation with
warnings as errors and renderer Clippy passed after correcting two matrix API
calls to the pinned glam version. An initial untyped JSON-array cast was
replaced with a typed Decodable manifest before inspection succeeded.

Full logs, float dumps and images remain ignored under `.scratch/gfx-003/`:

- `controls-fix-check-2026-11-28.log`, `native-images-final-check-2026-11-28.log`, and the separate controls commit above.
- `material-guides-clippy-2026-11-28.log` (initial errors) and `-rerun.log`.
- `material-inputs-2026-11-28.log`, `material-inputs-metal-validation-2026-11-28.log`, and `default-fixture-regression-2026-11-28.log`.
- `native-study-compile-2026-11-28-rerun.log`, `native-inspection-2026-11-28.log` (initial manifest refusal), and `native-inspection-2026-11-28-rerun.log`.
- `native-images-2026-11-28.log`, `native-images/inspection.json`, and `native-images/comparison.json`.
- `native-study-final-compile-2026-11-28.log`, `native-final-inspection-2026-11-28.log`, `native-images-verified-2026-11-28.log`, and `native-repeat-identity-2026-11-28.json` record the final-source repeat.
- `native-final-invalid-normal-2026-11-28.log` and `native-final-invalid-argument-2026-11-28.log` record expected exits 1 and 2.
- `native-invalid-normal-2026-11-28.log`, `image-study-controls-2026-11-28.json`, and `image-study-host-2026-11-28.json`.
- `hdr-quantization-control-2026-11-28.json` records the additional half-float rounding control.
- `image-study-manifest-2026-11-28.json` identifies source/input/output hashes.

GPU timing, latency, frame-time distribution, resident/internal MetalFX memory,
motion stability, jittered sampling, full viewer materials, transparency,
water, avatars and human visual acceptance remain unmeasured/unvalidated.
No shared Preferences, grid, credentials or creator-owned assets were used.
GFX-003 remains incomplete; this local still-image candidate is deferred.
GFX-004 stays independent and is not started by this result.
