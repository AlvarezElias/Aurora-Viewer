---
id: "GFX-001"
title: "Native MetalFX temporal reconstruction"
area: "Reconstruction"
stage: "integrated"
interest: "High"
researched: "2026-11-22"
updated: "2026-12-13"
summary: "Official MetalFX with fork camera settling reduced preview work in motion. The former fork was steadier at rest."
next_step: "Validate the portrait and first preview in a busy scene, then compare effective windowed and full-screen settings."
evidence: "OFFICIAL-2026-12-13.md"
---

# GFX-001: Native MetalFX temporal reconstruction

[Current implementation and comparison](OFFICIAL-2026-12-13.md). Earlier prototype notes below are historical.

[Epic](../../README.md) · [Analysis](../../ANALYSIS.md) · [Validation](../../VALIDATION.md)

| Field | Value |
| --- | --- |
| Target | M3 Max, with runtime OS/device support checks |
| Dependencies | Native texture/command interoperability and existing FSR/TAA inputs |
| Evidence | [Viewer validation](RENDERER-2026-11-27.md) and [bounded measurements](MEASUREMENTS-2026-11-27.md); overall benefit and human acceptance pending |

## Personal integration · 2026-12-13

Merge `5ae0c8821` integrates `feat/gfx-001-metalfx` through `feac3f050` on top of
`d54275648`. The task branch remains available. Read the
[upstream assessment](UPSTREAM.md) before proposing any official change.
The [reuse experiment and integration check](SCALER-REUSE-2026-12-13.md)
separate the feature benchmark from the merged demo. Human acceptance, first-preview latency and the uncapped comparison
remain open.

## Implementation history

Started on 2026-11-23 from personal `develop`, in `feat/gfx-001-metalfx`.
The independent [native probe](../../../../../scripts/metalfx-probe.swift)
confirms `supportsDevice` and encodes four synthetic frames on the M3 Max,
including first-use/cut resets, with Metal API validation and a numerical
output check. It also handles a simulated unsupported-device result.
This prototype does not run inside Aurora; no anti-aliasing setting is added.
See [the experiment record](EXPERIMENT.md) for the commands, storage-mode
bug found by validation, observed output and exact remaining integration gates.

On 2026-11-26 this branch was merged with official main. The installed 0.9.13
viewer reproduces a completely black image offline with ray tracing off,
while the independent MetalFX probe still passes. See the
[synchronization and diagnostic record](UPDATE-2026-11-26.md). Rust 1.100.0,
PowerShell and `gh` are now installed; `gh` is not authenticated. The human
has authorized local Mac development in the fork rules. The subsequent
[terrain shader repair](REPAIR-2026-11-26.md) follows upstream #4945 and
passes the full local checks. The same-binary comparison is black with the
original shader and renders normally with the correction, without compiler
errors. The human selected this tested main-based build instead of a separate
0.9.13 backport; it was packaged and installed locally on 2026-11-27 (see
the repair record). Human session acceptance remains pending. No FSR benchmark
is claimed.

On 2026-11-27 the [wgpu round-trip example](INTEROP-2026-11-27.md) passes
eight synthetic frames with Metal API validation and a negative control.
The pinned wgpu forbids mixed raw/wgpu encoders: a production path must split
the frame into ordered producer, native and consumer buffers on one queue.
This gate adds no viewer mode and does not validate motion/jitter or quality.

The [viewer slice](RENDERER-2026-11-27.md) now implements GPU preparation,
same-queue submission, completion ownership, alpha/depth resolve and native
Preferences controls. Full local checks pass (12,673 tests); the final
fourteen-case offline API matrix passes, including teleport, matched FSR
water, HUD/DoF and a saved photo. Image review found extra stair-stepping
and the jitter sign was corrected against Apple's coordinate mapping; final edges are smoother.
The human resolved the startup Keychain prompt. [Measurements](MEASUREMENTS-2026-11-27.md)
now record capped GPU/memory cost, with no overall performance gain established.
An uncapped native sample is rejected because it has no complete rendered
frames; a separate human-validation launch continues drawing normally.
The human found no visible improvement and requested the quality control
directly below antialiasing. The option remains experimental. GFX-002 remains
unstarted, and the human selected GFX-003 as the next independent task.

## Outfit portrait follow-up

The human reported camera stutter in the outfit portrait with the background
removed and a reconstruction-quality effect visible in full screen.
[Reproduction and first correction](OUTFIT-STUDIO-2026-12-03.md) · [Scaler reuse and measurements](SCALER-REUSE-2026-12-13.md)

## Outcome

Offer native MetalFX temporal reconstruction as an optional macOS path and
compare its quality/performance with FSR 3.1. Preserve unsupported-device
fallbacks and existing platform behaviour. This task does not implement
generative relighting, frame generation or a new lighting model.

## Starting points

- [Renderer dependencies](../../../../../crates/aurora-render/Cargo.toml).
- [FSR inputs and host code](../../../../../crates/aurora-render/src/fsr.rs).
- [Motion preparation](../../../../../crates/aurora-render/src/shaders/fsr/prepare_inputs.wgsl).
- [Temporal/postprocessing integration](../../../../../crates/aurora-render/src/renderer.rs).
- [Native Metal precedent](../../../../../crates/aurora-render/src/xr_metal.rs).

Read the relevant source and current ownership again when starting code;
the paths are implementation entry points, not a frozen patch plan.

## First implementation slice

1. Branch from current personal `develop` in an isolated task worktree.
2. Check the exact MetalFX API, OS availability and `supportsDevice` result;
   record unsupported behaviour before enabling any new mode.
3. Prove GPU texture and command interoperability in a bounded experiment (the
   synthetic round trip passes; production wrapping remains pending),
   with resource lifetime and wgpu usage tracking explicit.
4. Prepare motion format/direction/scale, reverse-Z depth, exposure and jitter.
   Do not pass FSR's exposure or masks through without checking conventions.
5. Insert reconstruction in the temporal stage before postprocessing; avoid
   stacking it on top of FSR/TAA as a second temporal reconstruction.
6. Reset history on first use, camera cuts, teleport/origin shifts, size and
   method changes. Create expensive resources outside the steady frame loop.
7. Expose the option only after the path works; follow shared widgets and
   English/French/Japanese catalogue rules for any viewer text.

Any new module, dependency or launch option updates its corresponding
architecture, notices or testing documentation in the implementation change.

## Acceptance checklist

- [x] Device support and initialization/refusal/fallback behaviour recorded, with hardware/CI limits explicit.
- [x] No production per-frame CPU image readback or synchronous GPU wait added by reconstruction.
- [x] Full-resolution reference and matched-input/output FSR/MetalFX comparison recorded (capped).
- [x] Bounded GPU cost, Metal allocation and frame-time variation measured on the M3 Max; uncapped throughput remains inconclusive.
- [ ] Motion, disocclusion, animated textures and reactive effects checked.
- [ ] Hair, water, glass, particles, emissives and fine geometry reviewed.
- [ ] UI/HUDs, depth-dependent effects, selection and photos remain correct.
- [ ] Appropriate checks/CI and demo comparisons pass; limits recorded.
- [ ] Human accepts the image and smoothness before an upstream PR.

## Decision gate

Advance only if equivalent comparisons show a useful quality or performance
benefit without material regressions. Otherwise record the result and retain
the existing rendering choice. A support-table entry is not an acceptance test.

## Sources

- [Apple: temporal scaler descriptor](https://developer.apple.com/documentation/metalfx/mtlfxtemporalscalerdescriptor)
- [Apple: MetalFX integration and reactive masks](https://developer.apple.com/videos/play/wwdc2025/211/)
- [Apple: GPU feature tables](https://developer.apple.com/metal/Metal-Feature-Set-Tables.pdf)
- [Rust bindings reviewed during research](https://docs.rs/objc2-metal-fx/0.3.2/objc2_metal_fx/)
