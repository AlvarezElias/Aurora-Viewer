---
id: "GFX-003"
title: "Neural denoising for lighting"
area: "Lighting"
stage: "measured"
interest: "Exploratory"
researched: "2026-11-22"
updated: "2026-11-28"
summary: "Native 1x still comparison completed 33 validated frames on M3 Max after synthetic guide checks. Frame 32 had 48.10% more RMSE than the existing filter; this candidate fails the quality gate."
next_step: "Keep the existing filter and defer this fixed-pattern static candidate. Any different sampling/motion experiment needs separate evidence; viewer interop, cost and human acceptance remain open."
evidence: "NATIVE-IMAGES-2026-11-28.md"
---

# GFX-003: Neural denoising for lighting

[Epic](../../README.md) · [Analysis](../../ANALYSIS.md) · [Validation](../../VALIDATION.md)

| Field | Value |
| --- | --- |
| Dependency | A selected noisy lighting/reflection effect and suitable auxiliary buffers |
| Evidence | [Source-signal GPU prototype](EXPERIMENT-2026-11-28.md), [native capability/allocation probe](NATIVE-PROBE-2026-11-28.md), and [source/buffer study](SOURCE-STUDY-2026-11-27.md); [native still comparison](NATIVE-IMAGES-2026-11-28.md) failed its quality gate; no interactive timing comparison |

## Selected study slice

Use GTAO's existing screen-space indirect light (SSIL), produced by
`main_bitmask` in `shaders/gtao.wgsl`, with `AURORA_DEMO_BOUNCE=1`.
The red/green walls and white receiver already provide an offline fixture.
The [study](SOURCE-STUDY-2026-11-27.md) records the raw RGB source, current
filter, buffer formats/conventions, missing material auxiliaries, reference
construction and explicit stop criteria.

The [continuation record, 2026-11-28](CONTINUATION-2026-11-28.md) refreshes
GitHub overlap, records the SDK inventory, and orders the implementation gates.
The first slice is diagnostic raw/filter/reference capture; native capability,
material guides and the denoised comparison follow. The subsequent
[executable source-signal experiment](EXPERIMENT-2026-11-28.md) now passes on
the M3 Max, including a Metal API validation repeat. It records clear raw
grain and residual mottling after the existing filter, a converged reference,
and unchanged baseline/AO controls. The earlier `prototype` stage referred
to this bounded source experiment. The current `measured` stage refers to the
negative native still comparison below, not a working viewer denoiser.
GFX-004 remains independent.

This task starts independently from personal `develop` at `af30a897d`.
GFX-001's local `1de8986f7` is context, not a dependency or a merge base;
the human reported no visible demo improvement there. GFX-002 is outside
this study. The only production change factors the existing SSIL estimator
into a helper with its original viewer phase/quality. The new headless example
uses that helper and the existing filter; no dependency, shared setting or
installed app changes.

## Native feasibility slice

The [standalone native probe](NATIVE-PROBE-2026-11-28.md) confirms device
support and creates the denoised scaler with all eight private/tracked
textures at 1× and 1.5× on the M3 Max. It also gates a simulated unsupported
device before creation. The framework reports scale support from 1 to 3;
only the two recorded scales were instantiated. Output requires shader
read, shader write and render-target usage. The capability probe encodes zero
frames; the separate experiment below checks static guides and inference.
Viewer fallback remains open.

## Native image slice and decision

The [native image experiment](NATIVE-IMAGES-2026-11-28.md) prepared and
visually/numerically inspected synthetic signed world normals, diffuse/specular
albedo, linear roughness, actual reverse-Z depth, zero motion and composed HDR.
Metal, procedural-detail and emissive probes passed their input controls.
It completed 33 native frames at 1× under Metal API validation; a history
reset reproduced the first frame exactly. This is offline file transfer,
not a live wgpu/native bridge or a viewer material-export implementation.

Native frame 32 visible RMSE is 0.019205 versus the current filter's 0.012967,
with changed clean surfaces and softer edges. The candidate fails the quality
gate and is deferred. Keep the current filter; the fixed-pattern, unjittered
still result does not reject all MetalFX configurations. The controls-test
compile blocker is separately fixed in local `a038f72d2`; full workspace
checks now pass. No integration or human acceptance is claimed.

## Upstream overlap check — 2026-11-28

The fork's `main` advanced by 141 commits to the official `66af78d9a`.
The SSIL shader `crates/aurora-render/src/shaders/gtao.wgsl` is identical
between the official base of this task (`68e78e860`) and that tip. The
GTAO host change in [#4795](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4795)
updates a comment only. The latest official fixes for foliage sparkle and
invalid normals ([#5165](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5165)
and [#5235](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5235)) affect
ray-traced indirect light. No open official PR matched the MetalFX search
and no open issue matched SSIL. The related NVIDIA Ray Reconstruction
proposal [#4538](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4538)
remains open at the time of this check.

A trial merge of `a67217c10` with `66af78d9a` reported conflicts in
`ARCHITECTURE.md` and `TASKS.md`. The camera controls file merged
automatically, but the resulting code was neither built nor tested. The
trial did not change the experiment branch, so its measurements and green
workspace check still refer to `a67217c10`. Recheck the overlapping files
before running the experiment on a newer baseline.

## Outcome

Evaluate whether MetalFX denoising can make a specific low-sample lighting
or reflection effect useful at an interactive budget. Adding a denoiser to
today's final raster image does not itself add ray tracing, global illumination
or DLSS-style generative materials.

## Design to investigate

Choose a bounded source effect before committing to a new path tracer.
Define its noise characteristics, reference image and budget. Establish
noise-free normal, diffuse/specular albedo and roughness buffers alongside
colour, depth and motion. Check conventions and texture formats explicitly.

Consider optional specular hit distance, denoising strength and transparency
overlay inputs. Mirrors and glass may need auxiliary properties representing
the reflected/transmitted surface. Sky and already-clean effects should not
be denoised indiscriminately. Review the fork/official product scope in the
[decision log](../../DECISIONS.md) before a neural feature enters a build.

## Acceptance checklist

- [x] A real source effect and a proposed comparison budget defined by source review.
- [x] Raw source and current filter inspected on the frozen synthetic fixture; remaining error measured against a converged screen-space reference.
- [x] Runtime device support, descriptor creation and texture allocation checked at the two recorded scales, with a forced-unsupported gate.
- [x] Standalone native encoding/completion and history reset verified on the static fixture.
- [ ] Viewer unsupported/error fallback verified.
- [x] Auxiliary inputs inspected through debug views on the bounded static synthetic material fixture; production export and moving inputs remain open.
- [x] Low-sample raw, denoised and converged higher-sample reference compared at 1×; native candidate failed the quality gate.
- [ ] Noise reduction, lost detail, motion stability and GPU/memory cost measured.
- [ ] Reflections, glass, emissives, disocclusions and avatars checked.
- [ ] Relevant dependencies, notices, checks and human acceptance recorded.

## Decision gate

Continue only if a concrete effect improves the viewer's appearance within
a viable budget. The static native comparison failed: defer this candidate and retain the existing
filter. A different sampling/motion design requires a new bounded comparison.
No neural denoising benefit, complete viewer performance or human acceptance
is established.

## Sources

- [Apple: denoised scaler descriptor](https://developer.apple.com/documentation/metalfx/mtlfxtemporaldenoisedscalerdescriptor)
- [Apple: auxiliary inputs and denoising](https://developer.apple.com/videos/play/wwdc2025/211/)
- [Apple: neural rendering integration](https://developer.apple.com/videos/play/wwdc2026/359/)
