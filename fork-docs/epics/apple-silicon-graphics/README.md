# Epic: Apple Silicon graphics

| Field | Status |
| --- | --- |
| Epic ID | GFX |
| Target hardware | M3 Max; measure the exact configuration before drawing conclusions |
| Initial research | 2026-11-22 |
| Fork documentation | 2026-11-23 |
| Research maturity | GFX-003 SSIL source/buffer study and continuation gates recorded; other external claims require rechecking before implementation |
| Runtime maturity | GFX-001 is experimental on its separate local branch; GFX-003 has a native static quality result that fails its candidate gate |
| Current study | GFX-003; bounded SSIL usefulness check before native integration |

## Purpose

Investigate native reconstruction and smoother presentation on Apple Silicon,
alongside experimental changes to the appearance of lighting and materials.
Generative image enhancement remains the human's main visual interest.
GFX-001 was the first implementation task. The human now selected the
independent GFX-003 study, with a short source-usefulness gate before a
native denoising integration. Generative appearance work remains the separate
GFX-004 track.

The original epic request authorized documentation and its personal `develop`
integration. The current GFX-003 continuation records source review and
experiment gates in its task worktree. The later continuation implements a
headless SSIL source experiment and shares the existing estimator helper;
a subsequent standalone native still experiment failed its quality gate.
It adds no viewer neural renderer path, installs no model and integrates nothing
into `develop`.

## Tasks

| ID | Task | Research | Implementation | Dependency / next gate |
| --- | --- | --- | --- | --- |
| [GFX-001](tasks/GFX-001/README.md) | Native MetalFX temporal reconstruction | Local experimental result on separate branch | Local `feat/gfx-001-metalfx`, `1de8986f7`; not imported here | Human reported no visible demo improvement; quality control moved below antialiasing; detailed records remain on that branch |
| [GFX-002](tasks/GFX-002/README.md) | Native frame interpolation | Analysed | Not started | Reuse GFX-001 input/interoperability work; design UI composition and frame pacing |
| [GFX-003](tasks/GFX-003/README.md) | Neural denoising for lighting | SSIL source and native still comparisons, 2026-11-28 | Synthetic guides passed; 33 native frames completed at 1×; frame 32 had 48.10% worse RMSE than current filter | Defer this fixed-pattern still candidate; keep current filter. Controls repair/checks pass; live motion, interop, cost and human acceptance remain open |
| [GFX-004](tasks/GFX-004/README.md) | Generative image enhancement | Analysed | Not started | Check model conditions and compare offline demo images before considering live integration |

GFX-003 and GFX-004 are distinct research tracks, not automatic successors to
frame interpolation. Their additional prerequisites may keep them at the
research stage even if GFX-001 and GFX-002 succeed.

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
download feature claim. GFX-003's source-signal example and small estimator
extraction remain local and unintegrated; GFX-001's separate experiment does
not validate a denoiser.
See [the decision log](DECISIONS.md) before moving from research to an
experimental build.
