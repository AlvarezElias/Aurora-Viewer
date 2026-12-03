# Epic: Apple Silicon graphics

| Field | Status |
| --- | --- |
| Epic ID | GFX |
| Target hardware | M3 Max; measure the exact configuration before drawing conclusions |
| Initial research | 2026-11-22 |
| Fork documentation | 2026-12-01 |
| Research maturity | Initial analysis recorded; external claims require rechecking before implementation |
| Runtime evidence on develop | GFX-004 offline stills measured on M3 Max. Human review pending. |
| First implementation task | GFX-001 |

## Purpose

Investigate native reconstruction and smoother presentation on Apple Silicon,
alongside experimental changes to the appearance of lighting and materials.
Generative image enhancement remains the human's main visual interest.
Start implementation planning with GFX-001, the first numbered task, while
keeping the other tracks explicit rather than implying that MetalFX supplies
generative relighting.

This index describes the work present on personal `develop`. The native MetalFX prototype and denoising investigations also have separate task branches.

[Start here when resuming this work](HANDOFF.md).

## Tasks

| ID | Task | Research | Implementation | Dependency / next gate |
| --- | --- | --- | --- | --- |
| [GFX-001](tasks/GFX-001/README.md) | Native MetalFX temporal reconstruction | Measured on the feature branch | Experimental on `feat/gfx-001-metalfx` | Retest the outfit portrait correction, investigate remaining scaler rebuilds, and measure windowed versus full-screen behavior. See the handoff. |
| [GFX-002](tasks/GFX-002/README.md) | Native frame interpolation | Analysed | Not started | Reuse GFX-001 input/interoperability work; design UI composition and frame pacing |
| [GFX-003](tasks/GFX-003/README.md) | Neural denoising for lighting | Two SSIL candidates tested | Offline on `codex/gfx-003-upstream-validation` | Both candidates exceeded the existing filter’s error. A new experiment needs a different hypothesis. |
| [GFX-004](tasks/GFX-004/README.md) | Generative image enhancement | Measured on M3 Max | Offline candidate closed, interactive feature deferred | [Review the two scene edits](tasks/GFX-004/PUBLIC-WEIGHTS-2026-11-30.md). Reopen for a permitted checkpoint or a candidate that addresses the fidelity losses and cost. |

GFX-003 and GFX-004 are distinct research tracks, not automatic successors to
frame interpolation. Their additional prerequisites may keep them at the
research stage even if GFX-001 and GFX-002 succeed.

## Official baseline integrated on 2026-12-01

Personal `develop` moved from official ancestor `68e78e860` to
`8b0ba80e5` (300 official commits). The personal `main` mirror advanced
72 commits from `66af78d9a`. The GFX-004 measurements above use the
previous baseline. After adapting three upstream compact-camera test fixtures to the fork lens field, the merged workspace passed `scripts/check.ps1` on macOS (13,370 passed, 0 failed, 70 ignored). The fork tracker also passed its 21 tests. Visual acceptance of GFX-004 remains open.

| Official change | Use for the fork |
| --- | --- |
| [Terrain shader fix for M3 and newer Macs](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4945) | The fix for black terrain-pipeline startup is part of the baseline for future scene captures on our M3 Max. |
| [TAA reprojection](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5394) | Static pixels no longer sample history one jitter offset away. Compare native reconstruction against this corrected TAA baseline. The earlier GFX-004 fixtures used SMAA. |
| [FSR frame generation](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5239) | For GFX-002, reuse the world/UI composition boundary, motion and depth inputs, and separate drawn/presented rates. Its Vulkan presenter supports Windows and Linux. Metal presentation still needs its own implementation and timing. |
| [Alpha-blended avatar lighting](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5402) | Ray-traced lighting now uses the visible surface depth for hair and other blended layers. Compare a new reference capture at matching settings when judging hair artefacts. |
| [DLSS setup](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4885) and [Ray Reconstruction](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4538) | Official NVIDIA features target Windows and Linux. They supply no Apple-compatible generative checkpoint for GFX-004. |

## Shared documents

- [Analysis and sources](ANALYSIS.md): rendering baseline, API scope,
  experimental ports and external measurements.
- [Decisions and open questions](DECISIONS.md): accepted documentation scope,
  proposed runtime design and unresolved policy/model questions.
- [Validation plan](VALIDATION.md): reproducible comparisons, evidence format
  and human acceptance gates.

## Definition of success

Each implemented option demonstrates a useful visual or performance benefit
against an equivalent baseline and remains optional. Unsupported configurations
retain their existing path. GPU work stays on the GPU, input and simulation
remain responsive, and permissions and shared-world behaviour stay intact.

Record failed experiments as well as successful ones. Do not promise higher
FPS, more realistic lighting or parity with NVIDIA from API availability or
results measured by another project on another chip.

## Scope boundaries

These are personal-fork proposals, not an upstream roadmap or an official
download feature claim. No assets, models, renderer code, settings, network
protocols, dependencies or CI configuration are changed by this epic's
documentation commit. See [the decision log](DECISIONS.md) before moving from
research to an experimental build.
