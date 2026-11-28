# GFX-003 continuation gates — 2026-11-28

[Task](README.md) · [Source study](SOURCE-STUDY-2026-11-27.md) · [GFX-004](../GFX-004/README.md)

Status: research continuation and documentation. No renderer implementation,
native support query, inference, image comparison or GPU measurement in this
record. GFX-003 remains `analysed`.

Later continuation on the same date implemented and ran the bounded
[source-signal experiment](EXPERIMENT-2026-11-28.md). That record supersedes
the execution states below: raw/filter/reference images and controls passed;
native denoiser and material-guide gates remain open. The plan below is kept
as the pre-experiment decision record. The subsequent
[native capability probe](NATIVE-PROBE-2026-11-28.md) also verified device
support and scaler/texture creation; it encoded no frames.

## Recommended next step

Continue GFX-003 with one bounded SSIL experiment before considering a general
native denoising option. The existing bounce fixture and separate RGB signal
make it a smaller question than a new lighting system. First establish that
there is visible noise or lost detail worth addressing; only then pay the
cost of preparing full material guides and connecting MetalFX.

GFX-003 addresses noisy lighting estimates. GFX-004 studies changes to the
apparent lighting, skin and materials. They have independent acceptance gates:
GFX-004 does not require GFX-003 to succeed. The recommendation is a short
SSIL usefulness check, not an obligation to finish all of GFX-003 before
exploring the human's primary generative interest.

## Refreshed source and collaboration inventory

The task still uses `codex/gfx-003-denoising-study` based on personal
`origin/develop` at `af30a897d3fc3d8665b0910ca54147ebc5d1fc6d`.
Both remotes were fetched on 2026-11-28. Fetched upstream main is now
`068846e2285c64f1cbc909095015a299f85ba583`, advanced since the source study's
`a3facb15e`. SSIL's shader remains identical to this task's base; the only
`gtao.rs` difference is still its normal-format comment. This research did
not merge that baseline or any part of GFX-001 into the task.

GitHub CLI access now works. The fork has issues disabled, no open PRs, and
no merged PRs in the requested recent list. Official open-issue searches for
`SSIL` and `denoising` returned no matches; a broader `indirect light` search
returned neighbouring traced-light bug reports, including
[#5004](https://github.com/Aurora-Viewer/Aurora-Viewer/issues/5004) and
[#5173](https://github.com/Aurora-Viewer/Aurora-Viewer/issues/5173). Their
titles identify different work; their causes and attachments were not
investigated here. They are not assigned, changed or treated as this task's
issue. Search results are not proof that no overlapping work exists.

Relevant open PRs found through denoising searches:

- [#4538: experimental DLSS Ray Reconstruction](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4538),
  open at `871e2791f11d1544aa239835521d0946ea476423`; description and available
  checks read, with no comments present. The description reports a new base
  colour target and conversion into diffuse/specular albedo and normal/
  roughness guides. This is unmerged work, not a buffer already available
  in the renderer audited for GFX-003.
- [#4537: optional DLSS super resolution](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4537)
  is the dependency named by #4538; its runtime is not a MetalFX solution.
- [#4879: reflection depth prepass](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/4879)
  is adjacent rendering work. It was identified, not reviewed or imported.

The author of #4538 reports that removing existing traced-effect filters
caused grain or specks, and that the default consequently keeps those
filters beneath reconstruction. The description also records missing
reflection hit distance/motion and visibility limitations for faint blended
surfaces and water. These are the author's Linux/NVIDIA observations, not
local MetalFX tests or evidence that SSIL will behave the same way. Screenshots
and grid results in that proposal were not independently validated here.

The useful lesson for this experiment is to retain the existing filter as
an explicit control and fallback, and inspect guide semantics before claiming
that a neural pass can replace it. Future material-guide work should check
the disposition of #4538 before implementing another export path. No NVIDIA
library, model data or code from that proposal is incorporated.

Recent official rendering merges include motion blur and Director shutter
work (#5124 and #5134), plus sun/moon rays (#5129). Keep those postprocessing
effects fixed or off in any future comparison. This record does not assert
that the older task baseline contains them.

## Gates before a useful prototype

| Gate | Concrete work | Evidence needed to advance | Current state |
| --- | --- | --- | --- |
| 1. Source usefulness | Expose SSIL raw RGB before blur, current filtered RGB, and a converged screen-space reference from identical frozen radiance/depth; keep AO unchanged | Matched crops show residual grain or a meaningful detail loss in the existing filter; reference convergence verified | Not implemented or captured |
| 2. Native feasibility | Query the denoised descriptor on the actual device; check creation, allowed scale, formats, usages and simulated refusal | Exact OS/device plus success/failure log; existing path retained on refusal | SDK headers present; runtime capability untested |
| 3. Guide correctness | Export noise-free material guides and decode normal/motion; inspect every input view on matte, metal, mapped and emissive test surfaces | Matching visibility/space/colour conventions, with camera/object motion and history reset checks | Buffer gaps documented; no guide export |
| 4. Bounded comparison | Run raw/current-filter/native/reference cases with equal source and reconstruction ratio | Image error, retained colour bounce, detail, motion stability and total GPU/memory cost within the proposed pilot budget | Not run |

The first implementation slice should deliver Gate 1's diagnostic capture
path and reference controls. They should be experiment-only and per-launch,
with their options documented in `docs/TESTING.md`. Do not add a user-facing
quality setting, replace the current filter or modify shared Preferences
to prepare this experiment. The detailed workload, budget and stop criteria
remain in the source study; the numeric budget is a proposal, not a result.

Before its first viewer capture, establish the exact baseline being built
and make sure it renders normally. This worktree predates GFX-001's later
official-baseline updates and terrain repair. Any needed baseline update
must preserve this study and remain distinct from importing GFX-001 itself.
A successful GFX-001 temporal-scaler probe is not a denoised-scaler support
test. The audit of current SDK headers found both native denoised-scaler
interfaces; header presence also does not prove runtime support.

## Stop or switch to GFX-004

Defer this SSIL candidate if the existing filter already preserves the useful
detail, its raw noise is not a visible problem, the native contract is
unsuitable, or complete cost exceeds the pilot budget. Save that negative
result without widening the scope to general lighting integration.

GFX-004's first gate would then be a fresh review of a chosen model's allowed
use and backend, followed by synthetic offline still-image comparisons with
exact settings and measured runtime/memory. Source-code licences and the
older external timings in the epic do not establish current model rights
or M3 Max performance. No model installation, download, bundling or inference
is part of this continuation. GFX-002 also remains outside the work.

## Validation and local evidence

The source-study and continuation documents are checked by the tracker
validator and existing tracker tests, then included in the regenerated
offline presentation. Full output is retained locally in
`.scratch/gfx-003/validation-2026-11-28.log`; SDK inventory and the PR
description snapshot are in the same ignored folder. No credentials are
included in those snapshots. The prior browser restriction on local `file:`
URLs remains respected; no browser workaround is attempted.

No renderer/shader checks, demo or inference run is claimed by those
documentation checks. No integration into `develop`, upstream PR, installed
app replacement or publication occurred. Human visual acceptance remains
pending an actual bounded experiment.

Later on the same date, the two controls-test compilation errors were repaired
in local `a038f72d2` and the full workspace check passed. The subsequent
[native still-image record](NATIVE-IMAGES-2026-11-28.md) supersedes the open
static guide/encoding state above: 33 native frames at 1× completed, but the
candidate failed its quality gate. It establishes no live interop, interactive
cost or human acceptance. The earlier observations remain historical evidence.
