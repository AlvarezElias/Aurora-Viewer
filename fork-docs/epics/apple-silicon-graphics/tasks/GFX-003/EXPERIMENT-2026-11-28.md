# GFX-003 frozen SSIL source-signal prototype — 2026-11-28

[Task](README.md) · [Source study](SOURCE-STUDY-2026-11-27.md) · [Continuation](CONTINUATION-2026-11-28.md)

Status: executable source-signal prototype, run twice on Metal. This is not a
neural denoiser prototype. No MetalFX denoising, interactive performance claim,
human acceptance or personal integration is recorded.

## Question and scope

Does the existing SSIL estimator leave visible grain or filtering error on
a controlled offline source, enough to justify investigating a denoiser?
The experiment uses the production estimator and its existing six-pass
light filter, with identical fixed source radiance, depth, normals, depth
mips and AO edges for all outputs.

The executable is
[ssil_study.rs](../../../../../crates/aurora-render/examples/ssil_study.rs).
Its [synthetic visibility shader](../../../../../crates/aurora-render/examples/ssil_study.wgsl)
uses the floor, red/green walls and white box of the bounce demo, translated
to a local origin. Illumination is a fixed diffuse/ambient approximation,
not Aurora's complete material/lighting pipeline. It loads no assets,
shared settings, cache or grid data, and opens no viewer window.

The production [GTAO shader](../../../../../crates/aurora-render/src/shaders/gtao.wgsl)
now factors the existing SSIL estimator into `indirect_light`. The viewer's
entry point keeps its original quality and fixed noise phase. The experiment
calls the same helper with additional sample phases. Baseline/current output
equality was checked against the pre-extraction shader, not assumed from the
refactor. No viewer quality setting, neural dependency or model is added.

## Configuration and method

- Base: personal `develop`, `af30a897d3fc3d8665b0910ca54147ebc5d1fc6d`;
  task branch `codex/gfx-003-denoising-study`, with local source changes.
- Host: macOS 27.2.1; GPU reported by wgpu: Apple M3 Max; native Metal backend.
  Rust 1.100.0 and pinned workspace dependencies, default dev profile and
  shared build gate. Dependency and lock files are unchanged.
- The fork-wide local-Mac build authorization is recorded in the newer fork
  workflow on GFX-001's branch (human decision, 2026-11-26). This older task
  base predates that documentation paragraph; no GFX-001 renderer code was
  imported or another worktree's settings changed.
- Extent: 640 × 360, full resolution, no temporal AA or scaling. Camera
  origin (-3.5, -3.0, 2.4), target (0.3, 0.3, 0.5), vertical FOV 55°.
- One deterministic visibility draw initializes all source textures. The
  source is never modified by a candidate's output. This is not an interactive
  warmup/timing run; loading fade and frame-620 capture rules do not apply to
  the headless executable.
- Raw: two slices, two steps on each side, fixed phase, at most eight depth
  candidates per texel. Filtered: that exact output through the existing
  six light-filter passes, reusing the fixed edges from production GTAO.
- Reference: nine slices, three steps per side, averaged over 64 and 128
  distinct deterministic R2 phase offsets. The usual `pixel_noise` temporal
  index wraps after 64; simply repeating that index would falsely appear
  converged. The experiment offsets the base noise directly instead.
- Linear RGB error is measured over visible surfaces only, excluding the
  background. Reference acceptance requires 64→128 RMSE ≤ 10% of raw→128
  RMSE. Higher sampling changes both variance and discretization bias:
  this is a converged screen-space-estimator reference, not physical truth
  or a guarantee that denoising can remove every remaining error.

Reproduction is documented in
[TESTING.md](../../../../../docs/TESTING.md#offline-ssil-estimator-study).
The two execution commands were:

```sh
cargo run --locked -p aurora-render --example ssil_study -- .scratch/gfx-003/run .scratch/gfx-003/baseline-gtao.wgsl
MTL_DEBUG_LAYER=1 target/debug/examples/ssil_study .scratch/gfx-003/validated .scratch/gfx-003/baseline-gtao.wgsl
```

The baseline shader was saved with `git show` from the base commit above.
Local source hashes and the metrics are retained in
`.scratch/gfx-003/run-manifest-2026-11-28.json`. HDR PFM outputs and identically
displayed PPM/PNG previews remain in ignored scratch; no binary captures are
committed. Previews apply linear ×4, clamp, then sRGB to every signal equally.
They show isolated indirect light, not a denoised final scene.

## Observations

| Measurement | Observed result |
| --- | --- |
| Raw versus 128-phase reference, linear RGB RMSE | 0.02987358 |
| Current filter versus reference, linear RGB RMSE | 0.02116248 |
| Existing filter's error reduction relative to raw | 29.16% |
| 64- versus 128-phase reference RMSE | 0.00029537 |
| Reference delta as share of raw error | 0.989%, below the proposed 10% limit |
| Two frozen raw runs | Bit-identical |
| Zero source radiance | Zero indirect RGB |
| AO before/after SSIL variants | Bit-identical |
| Original shader versus extracted estimator, this fixture | Bit-identical |
| Finite outputs / nonzero fixture signal | Passed |
| Metal API validation repeat | Enabled in native log; exit 0, no validation error |
| HDR outputs with/without native validation | All four SSIL/reference files byte-identical; metrics identical |

Visual inspection of `run/comparison.png` shows clear fine grain in raw
SSIL, substantially softened grain and broader mottling after the existing
filter, and a smoother colour-bounce reference. The box/contact structure
and opposite-wall colour bounce remain visible in the reference. The fixture
contains no patterned material, glass, avatar deformation or live camera,
so it does not establish preserved detail or stability on those cases.

GPU timestamps, frame-time distribution, latency, resident memory, power
mode, other GPU load, exact GPU core count and total physical memory were
not measured. The small source-signal experiment does not meet or reject
the earlier 1600 × 900 interactive budget. No neural candidate ran.

## Checks and limitations

- The example builds and executes successfully. The native validation run
  explicitly logs `Metal API Validation Enabled` and passes its controls.
- Renderer-only Clippy passed for all targets; the full workspace Clippy
  attempt reaches existing, unchanged camera-controls type errors:
  `ui/controls.rs:2249` expects `String` but receives `&str`, and line 2593
  mixes those types in a lens-label match. These files were not changed.
  The unrelated failures are not repaired or hidden by this task.
- Before the local commit, `check.ps1` ran: script parsing (PowerShell 7 on
  this Mac, not Windows PowerShell 5.1), all 66 shell-hook cases, task-cleanup
  checks and formatting passed. It stopped at Clippy with the same two
  unchanged viewer errors. Workspace unit tests were not reached. The GPU
  executable's assertions are separate from the workspace unit-test runner;
  the full check is not green.
- Documentation/format validation and exact renderer-only Clippy outcomes
  are retained in the local validation logs. Initial example descriptor/lint
  errors were corrected; the workspace camera-controls blocker remains.

Full logs are local: `.scratch/gfx-003/clippy-2026-11-28.log`,
`renderer-clippy-2026-11-28.log`, `ssil-run-2026-11-28.log`, and
`ssil-metal-validation-2026-11-28.log`. The pre-commit script output is
`precommit-check-2026-11-28.log`. The handoff reports only the result and
relevant unresolved errors.

## Result and next gate

The source has visible grain and measurable filtering error on this fixture.
That supports continuing the bounded investigation; it does not establish a
benefit from neural denoising. The next gate is the denoised descriptor's
actual device/format/usage support, followed by noise-free material guides
and a composed-HDR input. Keep the current filter as the explicit control
and fallback. Extend to the full viewer, motion and material-detail cases
before claiming a useful viewer feature.

Human visual acceptance remains pending. GFX-004 is independent and still
available if the native-contract or complete-cost gate fails. Nothing was
merged into `develop`, published, installed or submitted as an upstream PR.

Subsequently, the [native capability/allocation probe](NATIVE-PROBE-2026-11-28.md)
completed the device/creation slice of the next gate. Guide contents,
encoding, interoperability, viewer fallback and denoising quality remain open.

Later on the same date, the two controls-test compilation errors were repaired
in local `a038f72d2` and the full workspace check passed. The subsequent
[native still-image record](NATIVE-IMAGES-2026-11-28.md) supersedes the open
static guide/encoding state above: 33 native frames at 1× completed, but the
candidate failed its quality gate. It establishes no live interop, interactive
cost or human acceptance. The earlier observations remain historical evidence.
