# GFX-003 native denoised-scaler capability probe — 2026-11-28

[Task](README.md) · [SSIL experiment](EXPERIMENT-2026-11-28.md)

Status: native device support, descriptor creation and texture allocation
observed. No frames encoded, no inference, no quality/timing comparison,
no wgpu interoperability and no viewer fallback implementation.

## Question and configuration

Can this Mac create Apple's denoised scaler and allocate its inputs using
the candidate formats identified by the source audit?

The independent [Swift probe](../../../../../scripts/metalfx-denoising-probe.swift)
uses the installed Metal/MetalFX frameworks. It reads no assets, user settings,
viewer cache or credentials, installs no library/model, and opens no viewer window.
It is independent of GFX-001's temporal-scaler implementation. The source
experiment was committed locally as `f57dcb99d` before this continuation.

Observed host: Apple M3 Max, macOS 27.2.1 (build 26B131). The probe compiles
with the installed Apple SDK and warnings treated as errors. Both runtime
cases use `MTL_DEBUG_LAYER=1`; their logs explicitly confirm native Metal
API validation. All textures use private storage with tracked hazards.

## Observations

| Query/control | Observed result |
| --- | --- |
| `MTLFXTemporalDenoisedScalerDescriptor.supportsDevice` | true |
| `supportsMetal4FX` | true; the Metal 4 creation/encoding interface was not exercised |
| Reported input-content scale range | 1 through 3 |
| 640 × 360 → 640 × 360, scale 1 | Scaler created; all eight textures allocated and assigned |
| 640 × 360 → 960 × 540, scale 1.5 | Scaler created; all eight textures allocated and assigned |
| `--force-unsupported` | Gated before scaler creation, zero scalers and frames; exit 0 with explicit unsupported status |
| Invalid argument | Usage error, exit 2 |
| Frames encoded in any case | 0 |
| Native API validation errors in supported/unsupported runs | None |

`makeTemporalDenoisedScaler(device:)` returned the ordinary
`MTLFXTemporalDenoisedScaler` interface. Synchronous initialization was
requested. Optional reactive, hit-distance, denoise-strength and transparency
inputs were disabled, and auto exposure was disabled. No command buffer was
encoded: allocating/assigning textures with unverified contents would not
constitute a useful inference test.

The scale range comes from the device query. Only 1 and 1.5 were instantiated;
this record does not verify 3× operation. Scale 1 permits a future controlled
comparison without adding an upscale ratio as a second variable.

## Accepted allocation contract

Required usage comes from the created scaler, not a hard-coded assumption.
Allocated usage preserves that requirement and adds how the intended GPU
producer/consumer would access the texture. Pixel format, size, storage,
hazard tracking and required-usage inclusion are checked on the returned
textures.

| Input | Format | Required native usage | Allocated usage |
| --- | --- | --- | --- |
| Colour | `rgba16Float` | shader read | shader read + render target |
| Depth | `r32Float` | shader read | shader read + shader write |
| Motion | `rg16Float` | shader read | shader read + shader write |
| Diffuse albedo | `rgba16Float` | shader read | shader read + render target |
| Specular albedo | `rgba16Float` | shader read | shader read + render target |
| Normal | `rgba16Float` | shader read | shader read + render target |
| Roughness | `r16Float` | shader read | shader read + shader write |
| Output | `rgba16Float` | shader read + shader write + render target | same three usages |

The inputs remain 640 × 360; only output dimensions vary. In native usage
bits, inputs require 1 and output requires 7. The output therefore needs a
render-target-capable allocation as well as sampled/storage access in a
future bridge. Treating it as a write-only compute destination would omit
a queried requirement.

Aurora's current `Depth32Float` prepass texture was not passed directly to
the native scaler. This candidate uses a separate `r32Float` input, so a
future GPU preparation pass must produce matching reverse-Z depth. The
packed normal/motion prepass also remains distinct from these native input
textures. Successful allocation proves neither the values nor their
coordinate, material, exposure or motion conventions.

## Reproduction and evidence

See [TESTING.md](../../../../../docs/TESTING.md#native-denoised-scaler-capability-probe)
for the compile/run commands. Local evidence stays under `.scratch/gfx-003/`:

- `native-probe-compile-2026-11-28.log`: compiler output, final warnings-as-errors check.
- `native-denoiser-capabilities-2026-11-28.json` and `.log`: real queries, two allocation cases and native validation.
- `native-denoiser-unsupported-2026-11-28.json` and `.log`: forced unsupported gate.
- `native-denoiser-invalid-argument-2026-11-28.log`: expected usage-error control.

The JSON records contain only configuration, capabilities, formats/usages
and statuses. No GPU image data or credentials are recorded. Dependency and
Rust lock files are unchanged. The existing workspace camera-controls type
errors remain unrelated and unresolved. The required `check.ps1` was run
before each checkpoint: scripts/format checks passed, but both attempts
stopped at the same two `ui/controls.rs` Clippy compilation errors; workspace
unit tests were not reached. The second complete log is
`native-probe-precommit-check-2026-11-28.log`. Native Swift compilation and
the probe's runtime controls are separate checks and passed.

## Result and remaining gates

The device/creation gate is open for a bounded native experiment using this
contract. Next prepare and inspect actual noise-free world normals,
diffuse/specular albedo, roughness and converted depth/motion, then feed
correctly composed linear HDR lighting. Reuse the existing raw/filter/
reference controls at a matched scale. Do not feed the isolated SSIL
irradiance texture as if it were a final shaded scene.

Still open: encoding and completion errors, actual wgpu/native resource
ownership and ordering, history/cut resets, exposure/jitter/motion validity,
viewer fallback, full material/motion matrix, GPU/memory cost and human
acceptance. This capability result alone establishes no neural quality or
performance benefit and does not authorize a broad integration or release.

Later on the same date, the two controls-test compilation errors were repaired
in local `a038f72d2` and the full workspace check passed. The subsequent
[native still-image record](NATIVE-IMAGES-2026-11-28.md) supersedes the open
static guide/encoding state above: 33 native frames at 1× completed, but the
candidate failed its quality gate. It establishes no live interop, interactive
cost or human acceptance. The earlier observations remain historical evidence.
