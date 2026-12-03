# Apple Silicon graphics handoff

Updated 2026-12-03. Start here when resuming the graphics work in a new
session. Use `git worktree list` to locate the checkouts and verify their heads.
The commits below identify the tested work even if the branches advance.

## Status and what to resume

| Track | Current evidence | Next action |
| --- | --- | --- |
| GFX-001, temporal MetalFX | Experimental branch `feat/gfx-001-metalfx`, portrait fix `b09b287bb`. In the human's busy scenes FSR and MetalFX had similar performance. Native resolution was slower with several AA methods. Quality affected FPS in full screen, while the difference was hard to see in a window. | Human retest of the corrected portrait in the same scene. Investigate retaining the live scaler across portrait previews. Record drawable size, actual internal resolution, refresh, present mode and cap for a matched windowed/full-screen comparison. |
| [GFX-002, frame interpolation](tasks/GFX-002/README.md) | Design only. Rendered and presented FPS are separate. | Resume only as a separate presentation task. It is independent of neural lighting. |
| [GFX-003, lighting denoising](tasks/GFX-003/README.md) | Two SSIL candidates exceeded the baseline filter's error. Study branch `codex/gfx-003-upstream-validation`. | Resume only with a different hypothesis and a named signal to denoise. |
| [GFX-004, neural appearance](tasks/GFX-004/README.md) | InstructPix2Pix still experiment closed with a negative result. Interactive rendering remains open as a product objective. The [follow-up](tasks/GFX-004/NEURAL-LIGHTING-2026-12-03.md) defines the next experiment. | Capture paired synthetic lighting buffers and references first. Train a small bounded indirect-diffuse residual, then measure the held-out moving scenes on M3 Max. Proposed acceptance budget is 2 ms p95 incremental GPU time at 1080p or a measured net saving from replacing a pass. No trained checkpoint or viewer toggle exists yet. |

### GFX-001 evidence and build

Read the detailed reproduction from the feature branch:

```sh
git show b09b287bb:fork-docs/epics/apple-silicon-graphics/tasks/GFX-001/OUTFIT-STUDIO-2026-12-03.md
```

In the offline studio at 1920 × 1080 and a 60 FPS cap, each 256 × 256
preview recreated MetalFX once for the capture and again for the main view.
Waiting 250 ms for camera settling lowered preview rebuilds from 36 to 5
and raised median FPS from 48.0 to 59.9 during the camera segment. The
thumbnail refreshed after stopping. At rest the median per-second peak was
about 212 ms with MetalFX. The standalone cutout viewfinder also reached
the cap in its separate demo. The change addresses frequent hitches during
movement. The scaler rebuild cost and live-grid confirmation are open.
The branch passed 12,674 tests with zero failures and 64 ignored.

The standard app in /Applications was built from `be16d64f4` and the
separate installed MetalFX app from `1de8986f7`. The corrected dev bundle is
`.scratch/Aurora Viewer MetalFX Portrait Test.app` in the GFX-001 worktree.
It was built and signed before commit, so its version label still names the
experimental base. If the ignored bundle is missing, rebuild from
`b09b287bb` in its task worktree and package it with
`scripts/package-macos.ps1`. Compare FSR and MetalFX in the same binary.
Only the human connects to a grid. Both regular apps share Preferences.

### GFX-004 evidence

The 512 × 320 InstructPix2Pix runs took 8.09–8.49 s per image and altered
authored colours and patterns. The safety checker withheld the avatar
sample. MLX-DLSS requires permitted vendor weights. Its publisher's roughly
100 ms per input frame at 1080p is an M2 Max video-workflow reference, not an
Aurora measurement. Frame generation interpolates presentation frames and
does not reduce inference cost. Keep it off during neural-pass benchmarking.

## Delegation for a future session

When the human authorizes delegation, use short, independent assignments.
Each worker reads repository instructions and the relevant task note, takes
a distinct worktree if editing, and returns at most a short summary with
commit IDs or artifact paths, exact test settings, and open risks. Keep raw
logs and traces in the task's ignored scratch area.

| Agent | Ownership | Deliverable |
| --- | --- | --- |
| MetalFX renderer engineer | GFX-001 scaler lifetime, command ordering and memory accounting. Sole writer to the affected MetalFX renderer files. | Minimal patch and offline before/after showing the remaining at-rest spikes and whether the scaler is reused safely. |
| Graphics performance QA | Read-only review of renderer code. Owns reproducible paired runs and evidence, including windowed/full-screen resolution and timing checks. | Frame-time median, p95 and worst frames, effective sizes and cap, plus short reproduction steps and a human retest checklist. |
| Neural lighting prototype engineer | GFX-004 isolated pipeline and synthetic training fixtures. Coordinate any renderer capture changes with the lead before editing shared files. | Paired dataset and held-out split, provenance, model size, GPU and memory budget, and fidelity comparisons to a non-learned baseline. |

The lead owns integration, the task index, the validation decision and the
user-facing summary. Start with the renderer and neural work in parallel if
both are selected. QA can design comparisons and review independently, but
reserve the Mac GPU for one measured workload at a time and keep training
and builds outside the measurement window. Add a read-only reviewer only
when a patch is ready. Preserve the validated baseline until human acceptance.
