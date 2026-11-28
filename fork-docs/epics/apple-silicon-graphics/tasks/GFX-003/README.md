---
id: "GFX-003"
title: "Neural denoising for lighting"
area: "Lighting"
stage: "prototype"
interest: "Exploratory"
researched: "2026-11-22"
updated: "2026-11-28"
summary: "SSIL source prototype and native scaler/allocation probes pass on M3 Max, including 1x and 1.5x creation and an unsupported control. No neural frames encoded."
next_step: "Prepare and inspect material guides, converted depth/motion and composed HDR input, then validate native encoding and GPU ordering; workspace camera-controls errors remain external."
evidence: "EXPERIMENT-2026-11-28.md"
---

# GFX-003: Neural denoising for lighting

[Epic](../../README.md) · [Analysis](../../ANALYSIS.md) · [Validation](../../VALIDATION.md)

| Field | Value |
| --- | --- |
| Dependency | A selected noisy lighting/reflection effect and suitable auxiliary buffers |
| Evidence | [Source-signal GPU prototype](EXPERIMENT-2026-11-28.md), [native capability/allocation probe](NATIVE-PROBE-2026-11-28.md), and [source/buffer study](SOURCE-STUDY-2026-11-27.md); no neural execution or interactive timing comparison |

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
and unchanged baseline/AO controls. Stage `prototype` refers to this bounded
source experiment, not a working neural denoiser. GFX-004 remains independent.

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
read, shader write and render-target usage. All probe runs encode zero
frames; actual guide contents, inference and viewer fallback remain open.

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
- [ ] Actual encoding/completion and the viewer's unsupported/error fallback verified.
- [ ] Auxiliary inputs inspected through debug views.
- [ ] Low-sample raw, denoised and feasible higher-sample reference compared.
- [ ] Noise reduction, lost detail, motion stability and GPU/memory cost measured.
- [ ] Reflections, glass, emissives, disocclusions and avatars checked.
- [ ] Relevant dependencies, notices, checks and human acceptance recorded.

## Decision gate

Continue only if a concrete effect improves the viewer's appearance within
a viable budget. The source-signal prototype supports continuing, but native
auxiliary validation remains a prerequisite for a denoised comparison.
No neural denoising benefit, complete viewer performance or human acceptance
is established.

## Sources

- [Apple: denoised scaler descriptor](https://developer.apple.com/documentation/metalfx/mtlfxtemporaldenoisedscalerdescriptor)
- [Apple: auxiliary inputs and denoising](https://developer.apple.com/videos/play/wwdc2025/211/)
- [Apple: neural rendering integration](https://developer.apple.com/videos/play/wwdc2026/359/)
