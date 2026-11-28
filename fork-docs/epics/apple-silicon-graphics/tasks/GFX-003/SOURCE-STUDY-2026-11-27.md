# GFX-003 source-effect and buffer study — 2026-11-27

Status: source review completed; experiment planned. No rendered images,
native denoiser execution, GPU timings or human acceptance are claimed.

## Question and scope

Can neural denoising preserve the colour bounce and contact detail of Aurora's
existing low-sample screen-space indirect light (SSIL) better than its spatial
filter, at a useful total GPU cost? Select this signal before considering any
general renderer integration. No new ray tracer is needed for this study.

The study branch is `codex/gfx-003-denoising-study`, from personal
`origin/develop` at `af30a897d3fc3d8665b0910ca54147ebc5d1fc6d` after fetching
both remotes. The worktree contains that renderer. Latest fetched official
`upstream/main` is `a3facb15e2eaaae03c485c0091ec8f4dab34d180`.
GFX-001's local `1de8986f7d6c694715b94666a4adf2af924863d1` was inspected
read-only for context; none of its commits are imported. Its experimental
reconstruction result and the human's report of no visible improvement do
not establish a denoising result. GFX-002 remains outside scope.

The fork's `develop` is older than those two renderer revisions. This audit
distinguishes it from current upstream instead of silently updating the base.
The SSIL shader is byte-identical between this base and fetched upstream;
`gtao.rs` differs only in its normal-format comment. The newer renderer also
has traced GI/reflections and their own filters, described below.

## Source choice

| Candidate | Existing signal and limitation | Decision |
| --- | --- | --- |
| GTAO SSIL | Separate low-sample RGB, fixed spatial sampling pattern, edge-aware blur and a synthetic colour-bounce fixture | Select: smallest useful lighting experiment independent of hardware ray tracing |
| GTAO visibility | Scalar occlusion plus a bent normal, already temporally accumulated and blurred | Keep unchanged as a control; not a standalone radiance input for MetalFX |
| Screen-space reflections | Existing `ssr.wgsl` uses one reflected direction and a 48-step screen trace | Lowering march steps changes hit coverage; misses are not simply Monte Carlo noise |
| Soft sun shadows | Existing PCSS mask, 12 filter taps in the window, 32 in a photo, bilateral filtering | Valid alternate, but a scalar visibility mask needs lighting composition and is not the chosen RGB bounce signal |
| Current upstream traced GI/glossy reflections | Already have stochastic radiance, histories, variance guides and à-trous filtering in `rt_shadows.rs` | Revisit if SSIL fails its usefulness gate; importing newer RT infrastructure would enlarge this first experiment |

The Legacy Viewer source checkout at `b40b28362c6bd4ddfa36eb2767492599bd5d1afa`
was consulted read-only: `calcAmbientOcclusion` in
`indra/newview/app_settings/shaders/class1/deferred/aoUtil.glsl` uses eight
noise-rotated depth taps to reduce ambient light. That is the visibility
reference, not a neural or SSIL implementation to port. Aurora's own
`gtao.rs` documents SSIL as the visibility-bitmask method of Therrien et al.
No source code is ported and no additional author notice is needed here.

## Actual signal and scheduling

- [GTAO host](../../../../../crates/aurora-render/src/gtao.rs):
  `Gtao::targets`, `IndirectTargets`, `Gtao::encode`, `quality`, `quality_for`.
  `main_bitmask` writes linear RGB into `gtao light a` (`Rgba16Float`), before
  `denoise_il` / `denoise_il_final` ping-pong it. The allocation is held through
  views/bind groups, not exposed as an owned exportable raw texture.
- [SSIL shader](../../../../../crates/aurora-render/src/shaders/gtao.wgsl):
  `main_bitmask` samples the two sides of each horizon slice, tracks 32
  visibility sectors, gathers previous lit colour through `previous_radiance`,
  normalizes the result and applies `g.il.z` (strength). Thickness is 0.35 m,
  radius 1.5 m. Input radiance is clamped to 0..16, an estimator bias that
  denoising cannot remove.
- Its `pixel_noise(id.xy, 0u)` is fixed over time. SSIL has no dedicated
  temporal accumulation; GTAO's `temporal` pass accumulates visibility/bent
  normal, not indirect RGB. Averaging repeated still screenshots therefore
  cannot create a higher-sample SSIL reference.
- `previous_radiance` uses camera reprojection, not the sampled surface's
  object motion. Moving-source failures can therefore come from the estimator
  before any denoiser. The prepass motion also omits live lip morph motion
  (`motion_clips` in `object.wgsl`); it is not complete deformation motion.
- Quality 1 uses 2 slices × 2 steps × 2 sides (at most 8 depth candidates per
  texel); quality 2 uses 18, quality 3 uses 54. These are screen samples, not
  traced rays or guaranteed radiance hits. Quality 1/2 use six light blur
  passes (AO's two plus four), quality 3 uses five. Quality 0 and every quality
  at 1.8 MP or more run at half resolution, then upsample along depth.
- [Renderer](../../../../../crates/aurora-render/src/renderer.rs): SSIL runs
  after the depth prepass and before opaque scene shading. It reads the prior
  frame's `scene_copy`. After opaque shading and the underwater portion,
  `color_tex` is copied to that texture for refraction/SSR and the next frame.
  This is a feedback source, not a pristine direct-light-only buffer. Changing
  SSIL can change the subsequent input radiance.
- [Lighting](../../../../../crates/aurora-render/src/shaders/common.wgsl):
  `screen_indirect` is multiplied by the material's diffuse colour and, in
  PBR, material AO; the shared function also applies screen AO and a visibility
  share. The raw texture is not the final shaded outgoing colour.
  References must preserve this composition to avoid applying albedo twice.

## Buffer audit

All sizes below refer to internal scene resolution, not logical window size.
Having values in material evaluation or trace records is not the same as
having a noise-free, screen-aligned texture ready for a native consumer.

| Input | What this renderer actually produces | Required work for a bounded native experiment |
| --- | --- | --- |
| Lit colour | Resolved HDR `Rgba16Float`; `scene_copy` persists previous pre-transparent scene colour | Preserve an identical source snapshot for raw/reference branches; create current linear HDR colour composed with raw SSIL before postprocessing |
| Raw noisy light | Private `Rgba16Float` SSIL working texture, overwritten by the filter chain | Retain an owned texture or GPU copy before blur; expose raw/current-filter results without changing AO |
| Depth | Single-sample `Depth32Float` reverse-Z, far/clear 0; GTAO also makes view-depth `R32Float` mips | Match colour visibility and jitter; test native depth format/usage, convert on GPU if necessary; do not substitute the AO/contact depth when it describes another surface |
| Motion | Prepass `Rgba16Float` `.zw`, UV displacement current minus previous, Y down; previous UV = current UV − motion | Extract into a native motion input, propose `Rg16Float`; validate sign, pixel scale and jitter with camera/object/deformation motion, plus fallback where prepass writes none |
| Surface normals | Prepass `.xy`: octahedral world-space smooth mesh normal, no normal map; X may carry +2 composition marker | Strip the marker and decode to signed XYZ, propose `Rgba16Float`; for material detail, export the evaluated shading normal rather than passing packed XY or a noisy bent normal |
| Normal/roughness/metallic G-buffer | Conditional on SSR or rain surfaces: `Rgba8Unorm`, oct normal in XY, evaluated roughness Z, metallic W; produced during scene shading | It is available after SSIL generation, suitable before postprocessing; force an experiment-owned auxiliary path if absent, not unrelated visible effects |
| Diffuse albedo | Material value during shading; no dedicated screen texture in the audited G-buffer | Export linear diffuse albedo from the same material evaluation (metal diffuse reduced), with matching alpha/visibility; start with known matte demo materials |
| Specular albedo | No general noise-free screen texture | Export a Fresnel-aware approximation from the same PBR/legacy material logic; metallic alone, final lit colour and plain base colour are insufficient substitutes |
| Roughness | Available in conditional G-buffer, but not as a standalone texture | Extract to a proposed `R16Float` input; verify the API's linear convention against the BRDF's roughness mapping rather than squaring it by assumption |
| Strength/validity | No denoiser-strength mask | Propose `R8Unorm` validity/strength for selected opaque receivers; keep sky and already-clean/emissive areas out of the denoising experiment |
| Optional specular hit distance | SSIL has no specular secondary hit | Leave disabled; never label camera depth as specular ray length |
| Transparency overlay | No MetalFX-specific overlay | First fixture is opaque; later isolate/compose transparent surfaces and test their own visibility, glass and water before expanding scope |

Prepass packing and material output were checked in
[object.wgsl](../../../../../crates/aurora-render/src/shaders/object.wgsl)
(`depth_normal`, `gbuffer`, `eval_material` / `shade_material`);
[FSR input preparation](../../../../../crates/aurora-render/src/shaders/fsr/prepare_inputs.wgsl)
documents the existing motion sign conversion and camera fallback. Do not
blindly reuse FSR's prepared values, reactivity or exposure calibration.

On fetched upstream and GFX-001, `gbuf_format` additionally selects 16-bit
normalized or float precision, with eight-bit standard precision retained.
The semantic payload remains normal/roughness/metallic, not a complete
material G-buffer. Upstream RT adds `REFLECT_BASE_FORMAT` (`Rgba8Unorm` metal
base under reflection), `GUIDE_FORMAT` (packed normal, eye distance and
luminance moment), `DENOISE_FORMAT` (RGB plus variance), and GI hit/pick
textures. These do not constitute general diffuse/specular-albedo inputs;
the guides and hit data are not drop-in native auxiliaries. Their histories
also cannot be used as raw low-sample signals without a separate capture.

## Native API gate

Apple's [denoised scaler descriptor](https://developer.apple.com/documentation/metalfx/mtlfxtemporaldenoisedscalerdescriptor)
is available on macOS 26 and exposes device support, min/max content scale,
formats and optional masks. Query support on the actual device, validate
descriptor creation and required texture usages; none was executed here.
Do not infer denoiser support from GFX-001's temporal scaler support.

[Apple's integration session](https://developer.apple.com/videos/play/wwdc2025/211/)
places the combined denoiser/upscaler on composed lighting before postprocessing,
with noise-free world normals, diffuse/specular albedo and linear roughness.
It is not documented there as an isolated SSIL irradiance filter. Thus feed
the current HDR scene composed with noisy SSIL, and measure the effect region
and clean control regions separately. Feeding just `gtao light a` with guessed
albedos would be a different, unproven signal contract.

The [base API](https://developer.apple.com/documentation/metalfx/mtlfxtemporaldenoisedscalerbase)
also exposes matrices, reverse depth, jitter, motion scale, history reset and
per-input usage requirements. Use those to define the native texture contract.
Proposed formats in the audit are candidates, not verified supported formats.
Start at 1:1 only if the device's scale range permits it; otherwise match every
control's reconstruction ratio and include ordinary temporal reconstruction
without denoising. Never run FSR/TAA followed by MetalFX temporal denoising.

The independent task does not need GFX-001 accepted or merged. Its same-queue
producer/native/consumer ownership experiment is useful design evidence, but
a later bridge must separately prove resource lifetime, synchronization and
fallback for these extra textures. Keep production image work on the GPU.

## Planned offline comparison

1. Use the existing [bounce fixture](../../../../../crates/aurora-viewer/src/demo.rs)
   and [testing guide](../../../../../docs/TESTING.md): `AURORA_DEMO=1`,
   `AURORA_DEMO_BOUNCE=1`, `AURORA_DEMO_POS=131.5,134.5`,
   `AURORA_GRAPHICS_PRESET=high`, `AURORA_DEMO_SKY=midday`,
   `AURORA_AO=gtao:1`, `AURORA_SSIL=1`, `AURORA_SSIL_INTENSITY=1`,
   `AURORA_RENDER_SCALE=100`. Use a fixed camera and
   actual 1600 × 900 internal/output extent, below the half-resolution
   threshold. Confirm effective sizes/settings in logs; the documented spawn
   is a starting point, not a verified camera capture. Do not use `alt` modes.
   Launch title: `Test gfx-003-denoising-study [AUTOMATION - DO NOT TOUCH]`.
2. Warm 120 frames after assets/settings stabilize and wait at least through
   frame 620 for the loading fade. Save the exact camera/projection and GPU
   copy the source radiance once. Freeze that input for all still estimators;
   fix AO, depth, normals, exposure and composition. The required SSIL-only
   raw/filter/reference controls and source-freeze option do not exist yet.
3. Compare raw 2 × 2 × 2 SSIL, the same samples through the current six light
   blur passes, and the future native candidate. Build a first 9 × 3 × 2
   unfiltered screen-space reference from identical depth/radiance. Increase
   independent SSIL directions/steps or average 64 explicit sampling phases
   offline until its difference from a 128-phase result is small relative to
   candidate errors. A phase input must be added: repeated current frames
   use the same seed. This is a reference for the screen-space estimator,
   not physical ground truth; offscreen light and thickness bias remain.
4. Do not compare `gtao:1` against `gtao:3` screenshots as the sole evidence:
   that also changes AO, blur count, and feedback input. A photo path is not
   a substitute; its history and sampling may differ. Expose SSIL-only
   sampling controls or a bounded offline harness with identical inputs.
5. Inspect raw RGB, HDR composite, signed normal XYZ, diffuse/specular albedo,
   roughness, depth, motion and validity debug views before native execution.
   Add a small material probe with metal, rough/mapped surfaces and a clean
   emissive so incorrect albedo/normal contracts cannot hide in a flat box.
6. For motion, run matched 300-frame slow-camera, camera-cut and moving
   synthetic-avatar sequences after warmup. Reset history on cuts, resizes,
   missing source frames and mode changes. Record red/green bleed retention,
   contact edges, halos, disocclusion trails and clean-region detail. Exclude
   the candidate's output from its own source feedback during this controlled
   phase; separately test real feedback only after the fixed-input comparison.

### Proposed budget and decision criteria

This is a pilot budget, not a measured performance claim: target no more than
1 ms incremental median GPU time at 1600 × 900, no more than 10% p95 frame
time regression, and no more than 128 MiB additional resident allocations,
including the native effect's own resources. Measure preparation, extra
material writes, removed/current filters, native processing and composition
as one total; report real rendered FPS separately from any presented FPS.

At this extent, two RGBA16F albedos plus RGBA16F normals, RG16F motion,
R16F roughness and an R8 mask alone cost about 42.6 MiB (31 bytes/pixel).
Additional colour copies, reference targets, histories, alignment and native
internal allocations are excluded from that estimate and must be measured.

Use A/B/B/A blocks, four repetitions, 300 measured frames per block after
warmup, with the same power mode and other GPU load. Record GPU median/p95,
frame-time variation, resident memory and the sample method; no latency claim
without a separate method. Quantify linear RGB error against the converged
reference in receiver/interior/edge ROIs, temporal error after reprojection,
and clean-region error. Save identical-display-transform crops for human review.

Continue only if the raw signal has visible residual noise or the current
blur loses meaningful detail, and the candidate improves reference error by
at least 10% over the existing filter without reducing average colour-bounce
energy by more than 5%, visible trails or clean-region degradation. These
are proposed pilot thresholds; a numerically passing blur still needs visual
acceptance. Stop/defer SSIL if existing filtering is already adequate, the
native contract is unsuitable, or overhead exceeds the budget. A negative
result is useful and does not authorize a general denoiser integration.

## Configuration, checks and limits

Source-review host: macOS 27.2.1. Pinned repository Rust: 1.100.0. No runtime
GPU configuration, power mode, compiler execution or effective graphics
settings were measured. No inference dependency/model was installed and
no shared settings or grid data were read for this study.

Full issue/PR ownership inventory is unavailable: `gh` is installed but has
no authenticated session. Both remotes were fetched successfully. No external
issue, PR, publication or integration is part of this research request.
Local validation output is kept in `.scratch/gfx-003/validation.log`; the
handoff reports only counts and relevant failures. The tracker regression
suite passed all 21 tests; validation passed for four tasks, 12 Markdown
documents and 71 local links/anchors. The offline tracker was regenerated;
`git diff --check` passed. Full `check.ps1`, Rust workspace tests, demo
captures and native support checks were not run for this source-only study.
Documentation checks do not certify shader compilation, visual quality or
native compatibility. Browser visual QA of the generated tracker was blocked
by the browser policy rejecting local `file:` URLs; no alternative viewing
route was attempted. The generated data was checked offline instead.

Human acceptance is pending an actual bounded visual experiment. Expansion
to glass, water, mirrors, deforming avatars, emissives and arriving assets
must pass the shared validation matrix; opaque-fixture success alone is
insufficient. Fork product disclosure and any future distribution remain
subject to the existing decision log.
