# GFX-004: first still-image experiment — preparation and model gate

Follow-up: [public-weight comparison and camera-test fixes](PUBLIC-WEIGHTS-2026-11-30.md).
The report below records the original MLX-DLSS attempt.

Status at that attempt: executable adapter prepared; **actual generative inference is pending a
permitted model**. There are no processed images, model-load timings or warm
inference/memory measurements to assess yet. This does not close the first
experiment or the full GFX-004 feature.

## Question and authorized scope

Does the small MLX-DLSS neural-rendering transformer produce a desirable
lighting/material/skin change on three synthetic Aurora demo stills? The
comparison must retain identity, geometry, hair edges and fine patterns.
The result may be negative. Interactive performance, live integration and
motion are separate later gates. GFX-001–003 are not prerequisites.

The [human handoff](HANDOFF-2026-11-30.md) authorizes this personal local
experiment, dependency preparation and permitted artifacts. It does not
authorize accepting model agreements, redistributing weights, publishing a
build or merging/pushing any branch. No such action was taken.

## Source and configuration

- Base: personal `origin/develop`, refreshed 2026-11-30,
  `af30a897d3fc3d8665b0910ca54147ebc5d1fc6d`.
- Task-owned Codex worktree/branch: `gfx-004-generative-stills`,
  `codex/gfx-004-generative-stills`. Other runtime worktrees were not modified.
  Only the GFX-004 README, feasibility and handoff were imported from the
  uncommitted documentation source. The imported feasibility's unavailable
  overview link and superseded scope paragraph were adjusted locally.
- Official `upstream/main` was fetched to `a772f7229` for reference only;
  no upstream synchronization or integration was performed.
- MacBook Pro Mac15,11; Apple M3 Max, 30 GPU cores, 14 CPU cores; 36 GB unified
  memory. macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2.
- Xcode's initially missing Metal Toolchain was downloaded from Apple using
  `xcodebuild -downloadComponent MetalToolchain`: 27B47. No agreement was
  accepted automatically. The initial Swift build failed for that missing
  component; the subsequent build succeeded.
- Python 3.13.3; Pillow 13.0.0 in an isolated venv. Rust stays at the
  repository's 1.100.0, default dev profile and task-owned default `target/`.
- MLX-DLSS `e6e030caabe5f023bf367dd8328718f7ef8fcf3e`, fetched 2026-11-30;
  Python package metadata is 0.1.0, not a model version. The adapter uses its
  Swift API, not PyTorch, Core ML or a DLL runtime.
- MLX Swift 0.33.0 at `7ede4fd6d05f63305c1c0ebf4f8c1909a637c574`;
  Swift Numerics 1.1.1 at `0c0290ff6b24942dadb83a929ffaaa1481df04a2`.
- Intended checkpoint: the 31-block small FP8 neural-rendering network,
  converted to `NeuralRendering-Small.dlssmodel`. **No checkpoint was obtained
  or loaded**, so no local model-file hash or successful model run is claimed.
- AC `powermode=1` as reported by `pmset -g custom`; left unchanged. The
  normal desktop compositor remains active. No concurrent-renderer benchmark,
  isolated GPU-load sample or latency measurement has been performed.

## Actual adapter and measurement method

Versioned code and commands are in [scripts/gfx-004](../../../../../scripts/gfx-004/README.md).
The generated package, dependency checkouts, binaries, image outputs and logs
remain in ignored `.scratch/gfx-004/` and `.scratch/vendor/MLX-DLSS/`.

The adapter loads `MLXNeuralRenderer` with `.metalFused` and `.float16`, wraps
it in `NeuralRenderingFirstFrameBackend` and uses the standard profile:
style 0, tone/structure 1, intensity 1, automatic mask disabled, noise index 0.
Input/output and network are 512 × 320, processing scale 1. There is no
resampling, sharpening amplification, temporal history, SR, FG or denoising
substitute. RGB is SDR gamma-encoded sRGB float32; export is 8-bit PNG.

The planned actual run records the constructor separately from the first
materialized frame. Each of interior → exterior → avatar then has two
warmups and ten warm samples in the same process. Only the first case is
the first model frame; later first calls are labelled accordingly. Monotonic
wall timing includes first-frame preprocessing, head evaluation and host RGB
composition; the separate head timing ends at MLX `eval(output)`. PNG I/O
and model-file hashing are outside inference. A hashed/validated model may
already be in the OS cache; this is not a cold-disk benchmark.

Memory uses Darwin process peak RSS (`getrusage`, bytes), point samples of
Metal `currentAllocatedSize`, and MLX active/cache/peak-active allocator bytes.
They overlap on unified memory and are not added. Peaks are cumulative within
the process; allocator peak-active excludes cache and other processes.

The actual model run also retains intensity-0 output and a repeated still,
and produces original/result/absolute-difference ×4 panels. Deltas measure
change, not quality. A failed model/colour control must remain visible.
The harness refuses missing models and pixel-affine/synthetic substitute
architectures before producing an experiment result.

## Fixture preparation and visual controls

Three **actual Aurora offline world photos**, no grid assets, are prepared by
the capture command. Synthetic procedural scene geometry and generated
classic skin/hair bakes come from Aurora's demo. The UI remains outside the
512 × 320 photos. Per-launch settings fix a 1280 × 800 window, high preset,
SMAA, 100% render scale, 60 FPS cap and 2048 MB texture target. Photo capture
is at frame 720, screen/exit at 1100. Each fixture has a manifest and SHA-256.

Initial capture attempts were rejected: a retained portrait lens/photo state
blurred the scene and a close-up aimed at a panel instead of skin. Their
images/logs remain under `rejected-initial/` and `rejected-camera-only/`;
they are not accepted evidence. No shared Preferences were edited to fix
them. The launch-only `AURORA_DEMO_GFX004=1` resets camera/photo defaults,
disables depth of field and clears synthetic avatar display exceptions in
memory, gated by both demo and capture mode. It adds no generative renderer
path and changes no creator permission helper.

The final inspected fixtures show the red/green alcove and box filling the
interior image; polished-to-rough spheres, patterned panels and outdoor sky
in the exterior; and a front three-quarter head/upper torso with procedural
skin and hair strands in the avatar. This is a small open alcove, not a
complete interior; the synthetic face does not establish real resident
identity preservation. Fine geometry/patterns are present; legible-text
fidelity is not established by these inputs. Normal demo animation/time may
vary a recapture slightly; every model/control comparison reuses the same
preserved input bytes.

| Input | PNG SHA-256 | Size |
| --- | --- | --- |
| Interior | `455cd2b6ecec337f33cc51af901e6876264f1eea227ac83e44430197e6d52a5e` | 512 × 320 |
| Exterior | `6933e31102f26141b196f6af421f85bd73d73fcbd8b1ffb1142204f78e383655` | 512 × 320 |
| Avatar | `012c3556157e8e674aabdefeac00de8c79b24438400e8e5742222fccc3e7ad8c` | 512 × 320 |

`image-controls` passes **3/3 RGB-byte-exact round trips** through the native
ImageIO path. Those files are I/O controls, not generated results. The
original-only contact sheet is `.scratch/gfx-004/originals.png`.
Shared demo `settings.json` modification time and byte size are unchanged
before/after these captures (metadata only checked; no settings content
copied or edited). The effective logs confirm SMAA, 100% output scale,
60 FPS cap and `texture_target_mb=2048`, pressure 0. Internal render settings
use ACES/HDR intermediates; these exported PNG fixtures are SDR. This does
not test HDR inference. The initial portrait/visibility state was reported
and bypassed only in launch memory.

## Actual checks and limits

- Swift release build succeeds with the pinned resolved dependency versions;
  final incremental build with automatic resolution disabled: 2.30 seconds.
  This is compile time, **not model inference time**.
- MLX/Metal runtime-only scalar probe succeeds on Apple M3 Max. Its measured
  allocator/RSS fields are deliberately not used as model-memory evidence.
- Native image I/O controls: three originals preserved exactly. Missing-model
  command exits with a clear error before creating a run directory.
  Python and native CLI also reject a validation-only pixel-affine manifest
  with exit code 1 and no result directory. That negative control contains
  no weights and runs no inference.
- Python syntax compilation, `git diff --check`, tracker validation and
  local presentation regeneration pass. Tracker validation: 4 tasks,
  14 Markdown documents, 72 local links/anchors at this record's check.
- The task-owned dev viewer builds successfully; the small capture-default
  hook is the only Rust change. The final build uses the shared build gate
  and took 1m49s. The initial preparation invoked `Sync-BuildCache` but the
  managed worktree was outside that generated config's ancestor tree. Before
  the final build/check, its unchanged config was copied to the task-owned
  parent `.cargo/config.toml`; it points to the **same shared gate/slots**,
  not a second gate or custom target. The shared config was not edited.
- Required `check.ps1` was run: PowerShell 5.1 parsing, all 66 shell-hook
  cases, task-cleanup checks and Rust formatting pass. Workspace clippy
  stops in **unchanged** `ui/controls.rs:2249` and `:2593`: translated labels
  provide `&str` where the test code requires `String`. The exact file is
  unchanged from the base, verified by Git. In accordance with the task's
  ownership rule, these neighbouring camera test failures were not fixed.
  The test phase did not run; no full-workspace pass or CI pass is claimed.
  Raw log: `.scratch/gfx-004/check.log`. A PR/integration is outside scope.

## Model-use gate and exact missing input

The [pinned MLX-DLSS README](https://github.com/iamwavecut/MLX-DLSS/blob/e6e030caabe5f023bf367dd8328718f7ef8fcf3e/README.md#weights)
requires the user's own NVIDIA library and supplies neither binaries nor
weights. Its code is Apache-2.0; that is not a model-use grant. The runtime
accepts a converted package rather than executing the NVIDIA DLL on the Mac.

The exact preferred missing input is a **permitted
`NeuralRendering-Small.dlssmodel` directory**, including `manifest.json` and
its safetensors, with the acquisition/extraction provenance and basis for
this local use. Do not put it in Git. The documented converter is
`mlxdlss-weights all nvngx_dlssnr.dll OUTPUT_DIR` from that pinned source.
It requires separate Python extraction dependencies; they were not installed
because no authorized DLL/checkpoint was supplied.

If the human only has a vendor DLL, the supported small-network source is
`nvngx_dlssnr.dll` **310.9.16.0**, SHA-256
`2bc19bc09a7b89dd44f73e2ac0108fcc586e2154bdd0830f242f4f040e28789f`,
resource `WEIGHTS_CC_SMALL_FP8`, as identified in the
[pinned weight tooling](https://github.com/iamwavecut/MLX-DLSS/blob/e6e030caabe5f023bf367dd8328718f7ef8fcf3e/python/mlxdlss/tools/cli.py).
Possession or a matching hash establishes provenance, not extraction rights.
The 310.8.0.0 library supplies only the older HT network and is not this
preferred checkpoint. Neither `nvngx_dlss.dll` nor `nvngx_dlssg.dll` is the
needed generative model.

The [NVIDIA agreement linked by MLX-DLSS](https://developer.nvidia.com/downloads/dlss/license_agreement)
requires acceptance for SDK use and restricts reverse engineering and
circumvention. Merely accepting it does not establish permission for this
extraction/use. The reviewed material did not establish an applicable grant
for us to acquire/extract the checkpoint automatically. No legal conclusion
about the human's separate rights is asserted. No agreement was accepted,
no proprietary library/weights downloaded, and no third-party redistribution
mirror or prepacked overlay model was used. The project's
[publication discussion](https://github.com/iamwavecut/MLX-DLSS/blob/e6e030caabe5f023bf367dd8328718f7ef8fcf3e/PUBLICATION.md)
likewise separates source licensing from vendor terms.

## Result, acceptance and next step

The local runtime probe verifies MLX/Metal execution with a scalar sum only;
it is not neural-rendering inference or an image improvement. Generative
load/first-frame/warm timing and model memory are **unavailable**, not zero.
The three required before/after comparisons remain pending the model gate.

Human appearance acceptance is pending. A motion-sequence go/no-go cannot
be based on a scalar probe, unprocessed stills or third-party benchmarks.
Supply the permitted checkpoint/provenance, execute the single documented
`run` command, inspect the panels and controls, then ask the human whether
the visual change merits the short motion experiment. No live integration,
push, release, installed-viewer replacement or develop/main merge occurred.
