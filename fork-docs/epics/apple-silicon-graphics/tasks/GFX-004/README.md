---
id: "GFX-004"
title: "Generative image enhancement"
area: "Neural rendering"
stage: "integrated"
interest: "Primary"
researched: "2026-11-22"
updated: "2026-12-15"
summary: "Optional studio lighting with avatar shadows, generated surface detail, glossy reflections and indirect-light filtering on macOS."
next_step: "Compare skin, eyes, facial hair, garments and accessories in motion while preserving the same avatar."
evidence: "RELIEF-2026-12-13.md"
---

# GFX-004: Generative image enhancement

[Material detail and reflections](MATERIALS-2026-12-13.md) · [Studio lighting](STUDIO-2026-12-13.md) · [Moving shadows and optional viewer filter](OCCLUSION-2026-12-13.md) · [First panel experiment](PANEL-2026-12-13.md)

[Epic](../../README.md) · [Analysis](../../ANALYSIS.md) · [Validation](../../VALIDATION.md)

| Field | Value |
| --- | --- |
| Dependency | Suitable model/backend, permitted use, product scope and an offline comparison |
| Evidence | [Public-weight measurements](PUBLIC-WEIGHTS-2026-11-30.md) and [original MLX-DLSS adapter/fixtures](EXPERIMENT-2026-11-30.md) |

## Current scope on 2026-12-13

[Avatar material goals and human checks](AVATAR-2026-12-13.md) describe
the live options, identity constraints and the separate performance report.
The integrated milestone covers the original studio and indirect-light
options through `aead6dae1`. The material extension at `bcd884b27` and
[Metal fix](../../METAL-FOLD-2026-12-13.md) are local branch work.
[Avatar lighting](VOLUME-2026-12-13.md) adds a learned estimate of light
visibility and reduces sharpening on the same branch.
[Avatar surface detail](RELIEF-2026-12-13.md) adds learned relief and
directional highlights to known bake channels. Human review is pending.

The remaining sections record the separate whole-image experiment.

## Disposition on 2026-12-01

The first offline experiment is closed. Its stop criteria allow a negative result.
At 512 × 320 the two reviewable scenes took 8.09 and 8.49 seconds per warm image
on the M3 Max. The edits lost the red wall and changed the studded panel pattern.
The safety checker withheld the avatar, leaving facial identity unevaluated.
These observations rule out advancing this candidate to motion or live rendering.
The comparisons remain available for human review. [Measurements and panels](PUBLIC-WEIGHTS-2026-11-30.md)

Whole-image generative processing remains deferred. On 2026-12-01 the MLX-DLSS project
still required user-supplied weights. Our review found no publisher-provided
small checkpoint with documented permission for this use on macOS. The
existing three fixtures and runner can be reused if that input becomes
available. [MLX-DLSS model requirements](https://github.com/iamwavecut/MLX-DLSS#weights)

## Follow-up on 2026-12-03

The human reaffirmed in-viewer neural rendering as the product objective.
The failed InstructPix2Pix experiment remains closed. The next technical
candidate, frame budget and evaluation plan are in the
[neural lighting follow-up](NEURAL-LIGHTING-2026-12-03.md).

## Initial assessment — 2026-11-29

[The refreshed feasibility review](FEASIBILITY-2026-11-29.md) distinguishes official NVIDIA support, MetalFX features and community MLX/Metal inference. A bounded offline comparison is plausible after resolving model use; no local model run, M3 Max timing or live-viewer integration is claimed. GFX-001 and GFX-003 results do not substitute for this task.

## Outcome

Evaluate neural changes to apparent lighting, skin, materials and fine detail.
Preserve an immediate original/result comparison and an off switch. The effect
changes displayed pixels; it does not recover original high-resolution assets
or guarantee physically correct lighting, identity or text.

## First research direction — 2026-11-30

The human selected generative enhancement as the primary objective and
authorized [the first bounded runtime experiment](HANDOFF-2026-11-30.md)
in a separate session. GFX-001–003 are not prerequisites. The [preparation record](EXPERIMENT-2026-11-30.md) documents the
MLX-DLSS adapter and fixture controls. The [public-weight experiment](PUBLIC-WEIGHTS-2026-11-30.md)
reports the evaluated alternative, scene comparisons and local timings.
The original NVIDIA model and avatar appearance review remain pending.

## Candidates and limits

The [shared analysis](../../ANALYSIS.md#experimental-generative-routes)
records MLX-DLSS, its macOS overlay consumer and a separate Windows AMD port.
Apple-compatible inference is possible to investigate; a Windows DLL is not
directly executable on the Mac GPU. These projects do not establish an
integrated, temporally stable, interactive renderer on the M3 Max.

The [external measurements](../../ANALYSIS.md#external-performance-evidence)
include roughly 65 ms per small-network 1080p evaluation on an M2 Max and
reduced-resolution overlay results on an M4 Max. Treat them as cost warnings
for experiment design, not predicted M3 Max FPS. Recheck current versions
and the projects' fidelity limits before selecting a candidate.

## First experiment

1. Resolve the model's allowed use and keep proprietary data outside Git.
   No source-code licence alone authorizes redistributing model weights.
2. Use synthetic offline demo images covering skin, hair, reflective materials,
   indoor/outdoor light, signs and patterned clothing.
3. Compare originals and results with exact model settings, runtime/memory
   measurements and unwanted changes recorded.
4. If the image change is useful, test sequences for flicker, identity/text
   changes and temporal stability before considering a live engine bridge.

Do not start by installing an external capture tool into the viewer or
bundling a model. Production texture interoperability and synchronization
need their own prototype. A direct engine bridge might save capture work,
but the inference budget still competes with rendering.

## Later integration questions

Keep UI, cursor, names and HUDs outside generative processing where appropriate.
Determine colour-space/HDR handling and ordering relative to tone mapping and
upscaling from the model's actual contract. Lower resolution or less frequent
inference can lose detail or consistency; skipping frames is not automatically
a valid optimization. Preserve creator permissions and keep all enhancement
local, without Aurora-only shared metadata or signalling.

## Whole-image experiment checklist

- [ ] Permitted model use, dependency conditions and fork product scope resolved.
- [x] Original/result comparisons and M3 Max timings recorded for the interior and exterior with InstructPix2Pix. The avatar output was withheld.
- [ ] Identity, lettering, patterns and material fidelity evaluated.
- [ ] Motion sequences checked for flicker and coherence.
- [ ] Memory and GPU contention measured with Aurora rendering concurrently.
- [ ] HDR, UI, snapshots, exports and asset permissions handled explicitly.
- [ ] No claim of NVIDIA-runtime parity without a matching comparison.
- [ ] Appropriate checks and human acceptance recorded before integration.

## Decision gate

A useful visual change and viable complete cost must both be demonstrated.
An offline-only result is a valid research outcome; it does not automatically
justify a live viewer option. The official no-AI product claim and model
distribution remain open in [DECISIONS.md](../../DECISIONS.md).

## Sources

- [MLX-DLSS](https://github.com/iamwavecut/MLX-DLSS)
- [Embedding and measurements](https://github.com/iamwavecut/MLX-DLSS/blob/main/docs/embedding.md)
- [Recovery and fidelity limits](https://github.com/iamwavecut/MLX-DLSS/blob/main/docs/recovery-notes.md)
- [macOS overlay](https://github.com/gtrg55/dlss5-macos-overlay)
- [Overlay validation](https://github.com/gtrg55/dlss5-macos-overlay/blob/main/docs/VALIDATION.md)
- [Separate AMD port](https://github.com/danielblnc/DLSS-NR-on-AMD)
- [NVIDIA research](https://research.nvidia.com/labs/adlr/DLSS5/)
