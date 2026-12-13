# GFX-001 native support and encoding experiment

[Task](README.md) · [Shared validation](../../VALIDATION.md)

Status: native-only prototype passed on 2026-11-23. The subsequent
[wgpu round trip](INTEROP-2026-11-27.md) passes on 2026-11-27; viewer
integration, performance comparisons and human acceptance remain pending.

For the later main synchronization, newly installed tools and the independent
0.9.13 black-screen reproduction, see the [2026-11-26 update](UPDATE-2026-11-26.md).

## Question and scope

Can this Mac create and encode the native MetalFX temporal scaler using the
intended HDR/motion/depth formats and explicit exposure? This is the first
support gate, not a test of Aurora's rendered image or its FSR replacement.
The human requested starting GFX-001 on 2026-11-23. No other GFX task starts.

## Configuration

- Baseline/source review: `af30a897d3fc3d8665b0910ca54147ebc5d1fc6d`, fetched
  `origin/develop`; isolated branch `feat/gfx-001-metalfx`.
- Device returned by Metal: Apple M3 Max. System memory: 38,654,705,664 bytes
  (36 GiB, unified). GPU core count was not queried.
- Actual OS: macOS 27.2.1, build 26B131. Xcode 27.2, build 27B52;
  Apple Swift 6.4.2. These replace the initial research's reported OS for
  this experiment, not its historical record.
- Native frameworks from the installed macOS SDK; no added Cargo dependency,
  external model, downloaded runtime or change to `Cargo.lock`.
- Power mode and other GPU load were not controlled. No performance conclusion
  is drawn. No grid, viewer, shared profile or cached asset was accessed.
- Project tools: `gh`, `pwsh` and `rustup` are unavailable. The installed
  Homebrew Rust is 1.96.0; the project requires 1.100.0. No Cargo build with
  a substitute toolchain was attempted. AGENTS.md delegates macOS viewer
  compilation to CI; this independent native API probe does not build Aurora.
- Contributor/issue/PR overlap on GitHub could not be verified without `gh`.
  The Legacy Viewer checkout is missing; before renderer/behaviour changes,
  install it beside the repository via Repair / update or the clone command
  in AGENTS.md. The native capability probe does not port its code.

## Method

Run from the isolated task worktree; only the scratch directory is generated:

```sh
mkdir -p .scratch/swift-module-cache
xcrun swift -warnings-as-errors -module-cache-path .scratch/swift-module-cache scripts/metalfx-probe.swift support
xcrun swift -warnings-as-errors -module-cache-path .scratch/swift-module-cache scripts/metalfx-probe.swift smoke
env MTL_DEBUG_LAYER=1 xcrun swift -warnings-as-errors -module-cache-path .scratch/swift-module-cache scripts/metalfx-probe.swift smoke
xcrun swift -warnings-as-errors -module-cache-path .scratch/swift-module-cache scripts/metalfx-probe.swift simulate-unsupported
xcrun swift -warnings-as-errors -module-cache-path .scratch/swift-module-cache scripts/metalfx-probe.swift invalid
```

`support` queries `supportsDevice` before scaler creation, plus the available
scale range on macOS 14+. `smoke` checks its 2× scale against that range,
creates one scaler and tracked private textures on one device, and encodes
clears, four reconstruction calls and one diagnostic copy in one command
buffer on one queue. Input is 320 × 180; output is 640 × 360. Formats:
RGBA16Float colour/output, R32Float reverse-Z depth, RG16Float zero motion
and a 1 × 1 R16Float exposure texture containing 1. Auto exposure is off,
pre-exposure is 1 and jitter is zero. Resource usage comes from the scaler's
reported requirements, with render-target usage added for GPU clears.

The first three frames use RGB (0.25, 0.5, 0.75); the fourth changes to
(0.75, 0.25, 0.5). Reset is on for frames 0 and 3. After a completion
callback signals within 30 seconds, the probe checks successful command
status and every output RGB component for finiteness and absolute error
below 0.03 against the last colour. All resources stay alive through
completion. This is a diagnostic wait/readback outside the viewer, not a
production frame-loop design. Intermediate-frame history quality is not checked.

No warmup, timing sample collection, native/FSR run order or latency method:
those belong to the later equal-workload experiment. No rendered/presented FPS,
GPU cost, memory delta or frame-time variation was measured.

## Observations

- Real `supportsDevice`: **true**, supported input-content scales **1 to 3**.
- Native smoke: **exit 0**, four frames encoded, all 230,400 output pixels'
  RGB components checked. Maximum absolute error: **0.000244140625**.
- Metal API validation: **exit 0**, same output error, validation enabled
  and no API validation errors after the storage fix below.
- Simulated unsupported: **exit 2**, `simulated_unsupported_device`; no
  device/scaler allocation. Actual unsupported OS/GPU refusal is untested.
- Invalid mode: **exit 1**, `invalid_arguments`; no device/scaler allocation.
- Raw final logs/JSON are under ignored `.scratch/metalfx-*.json` and
  `.scratch/metalfx-validation.log`; they are diagnostic evidence, not captures.

The first validation run exposed an allocation bug: assigning only
`hazardTrackingModeTracked` to `resourceOptions` after setting `storageMode`
reset storage to shared. The unvalidated run passed numerically, but MetalFX
correctly rejected the output under validation. The probe now assigns
`[.storageModePrivate, .hazardTrackingModeTracked]` together. The corrected
validated run is the result above; the earlier unvalidated pass was insufficient.

## Renderer integration contract to prove next

The source review below identifies candidate mappings; none was tested with
Aurora or wgpu by this probe.

- Use the exact Metal device/queue owned by the render backend. Do not
  introduce a second independent submission queue. Native handles alone do
  not prove usage tracking, lifetime or synchronization correctness.
- Evaluate wgpu 30.0.1's `CommandEncoder::as_hal_mut` and explicit
  `transition_resources`, native encoder boundaries and resource retention.
  `xr_metal.rs` already retains/imports Metal textures; it does not establish
  safe arbitrary native writes within a wgpu frame. The bridge must round-trip
  a wgpu-produced texture through MetalFX and a downstream wgpu consumer under
  validation before changing `Backend`'s reconstruction selection.
- `shaders/object.wgsl::depth_normal` stores unjittered motion in `zw`.
  `shaders/fsr/prepare_inputs.wgsl::load_input_motion_vector` negates it to
  previous-minus-current UV and computes camera motion where necessary.
  Apple expects previous-minus-current pixel displacement: a candidate direct
  conversion is negative prepass motion with positive render-width/height
  scales. Camera-only, sky, disocclusion and animated geometry need explicit
  tests. FSR's dilated vectors are not a proven MetalFX input.
- Use reverse-Z explicitly. GPU-convert/copy depth into a format verified
  against the descriptor. Preserve a display-resolution depth for DoF,
  selection and other downstream effects, as FSR does.
- Verify the sign of `Backend::taa_jitter` in pixel coordinates against
  `renderer.rs`'s projection adjustment and Apple’s sampling convention.
  Zero-jitter smoke does not validate this mapping.
- Exposure is a separate MetalFX contract: the probe uses a 1 × 1 R16Float
  value of 1, pre-exposure 1, and auto exposure off. Do not pass FSR's
  internal exposure representation or reactive/composition masks unchanged.
- Insert as an alternative to the TAA/FSR branch in `renderer.rs` before
  DoF/glow/tone mapping, not as another temporal pass after it. Initialize
  resources outside steady-state encoding and reset on first use, cuts,
  teleport/origin shifts, size/method changes and GPU recovery.
- Expose no Preferences choice until this bridge works. Preserve the existing
  renderer on refusal and non-macOS platforms, with no production CPU image
  readback or synchronous wait added.

## Result and limitations

The native support/creation/encoding gate passes on this device. It says
nothing yet about interoperability, temporal image quality, FSR parity or
performance. This is an Aurora-specific experiment with no Legacy Viewer
feature/default change, UI setting, asset access or shared-world protocol.
The full acceptance checklist stays open. No upstream PR, integration into
`develop` or publication is part of this first slice.

Repository checks for this slice: tracker validation passes (4 tasks,
12 Markdown documents, 70 local links/anchors); all 21 tracker tests pass;
`git diff --check` passes. The offline tracker presentation is regenerated in
ignored `.scratch/fork-tracker/index.html`. Full `check.ps1` and viewer CI/demo
checks remain unavailable/pending as described above.

## Human acceptance

Pending. There is no viewer build/image to accept yet. Do not mark this task
validated or integrated from the native probe's exit code.

## Sources rechecked on 2026-11-23

- [Apple temporal descriptor](https://developer.apple.com/documentation/metalfx/mtlfxtemporalscalerdescriptor)
  and installed `MetalFX.framework/Headers/MTLFXTemporalScaler.h`: macOS 13
  temporal API; usage requirements, private output, exposure, motion and reset.
- [wgpu 30.0.1 command encoder](https://docs.rs/wgpu/30.0.1/wgpu/struct.CommandEncoder.html):
  native encoder access and transitions remain an implementation gate.
- [FSR input preparation](../../../../../crates/aurora-render/src/shaders/fsr/prepare_inputs.wgsl),
  [renderer](../../../../../crates/aurora-render/src/renderer.rs) and
  [Metal XR precedent](../../../../../crates/aurora-render/src/xr_metal.rs),
  at the source commit above.
