# Apple Silicon graphics handoff

Updated 2026-12-13. Start here when resuming the graphics work in a new
session. Use `git worktree list` to locate the checkouts and verify their heads.
The commits below identify the tested work even if the branches advance.

## Status and what to resume

| Track | Current evidence | Next action |
| --- | --- | --- |
| GFX-001, temporal MetalFX | Integrated on personal `develop` through `feac3f050`. Feature branch retained. [Measurements](tasks/GFX-001/SCALER-REUSE-2026-12-13.md) | Human retest in a busy scene, then compare windowed and fullscreen resolution, timings, refresh, cap and present mode. [Upstream assessment](tasks/GFX-001/UPSTREAM.md). |
| [GFX-002, frame interpolation](tasks/GFX-002/README.md) | Design only. Rendered and presented FPS are separate. | Resume only as a separate presentation task. It is independent of neural lighting. |
| [GFX-003, lighting denoising](tasks/GFX-003/README.md) | Two SSIL candidates exceeded the baseline filter's error. Study branch `codex/gfx-003-upstream-validation`. | Resume only with a different hypothesis and a named signal to denoise. |
| [GFX-004, neural appearance](tasks/GFX-004/README.md) | InstructPix2Pix still experiment closed with a negative result. Interactive rendering remains open as a product objective. The [follow-up](tasks/GFX-004/NEURAL-LIGHTING-2026-12-03.md) defines the next experiment. | Capture paired synthetic lighting buffers and references first. Train a small bounded indirect-diffuse residual, then measure the held-out moving scenes on M3 Max. Proposed acceptance budget is 2 ms p95 incremental GPU time at 1080p or a measured net saving from replacing a pass. No trained checkpoint or viewer toggle exists yet. |

### GFX-001 evidence and build

The fork keeps AA 8 for MetalFX and AA 7 for FSR. In
`AURORA_DEMO_AA_SWITCH`, 8 and 9 retain their frame-generation meanings,
so use 10 for MetalFX. Keep this distinction when replaying old recipes.
The earlier portrait test app predates reuse. Build from the merged
develop checkout for testing. Installed apps are unchanged by this merge.

The [first correction](tasks/GFX-001/OUTFIT-STUDIO-2026-12-03.md)
delays a preview until 250 ms after camera motion. The second keeps
the window and thumbnail scalers and renews scene bindings. The worst
stationary frame in the paired demo fell from 160.70 to 16.75 ms.
The first thumbnail still reached 70.28 ms. Only the human connects
to a grid. Shared Preferences persist across regular launches.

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
| MetalFX renderer engineer | GFX-001 scaler lifetime, command ordering and memory accounting. Sole writer to the affected MetalFX renderer files. | Investigate first-preview cost if human testing warrants it. Recheck upstream before adapting the scheduler. |
| Graphics performance QA | Read-only review of renderer code. Owns reproducible paired runs and evidence, including windowed/full-screen resolution and timing checks. | Frame-time median, p95 and worst frames, effective sizes and cap, plus short reproduction steps and a human retest checklist. |
| Neural lighting prototype engineer | GFX-004 isolated pipeline and synthetic training fixtures. Coordinate any renderer capture changes with the lead before editing shared files. | Paired dataset and held-out split, provenance, model size, GPU and memory budget, and fidelity comparisons to a non-learned baseline. |

The lead owns integration, the task index, the validation decision and the
user-facing summary. Start with the renderer and neural work in parallel if
both are selected. QA can design comparisons and review independently, but
reserve the Mac GPU for one measured workload at a time and keep training
and builds outside the measurement window. Add a read-only reviewer only
when a patch is ready. Preserve the validated baseline until human acceptance.
