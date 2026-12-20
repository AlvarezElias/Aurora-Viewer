# Metal scene compilation with sun shadows off

On the M3 Max the default demo reproduced the symptoms of
[upstream #6308](https://github.com/Aurora-Viewer/Aurora-Viewer/issues/6308).
This record describes the personal fork. The upstream report concerns an M4,
which was not tested here.

## Symptom and isolation

On both the original studio build (`aead6dae1`) and the material build
(`bcd884b27`), the initial pipelines worked. About four seconds after
specializing the scene, Metal reported `XPC_ERROR_CONNECTION_INTERRUPTED`
for folded object pipelines including opaque, masked and blended surfaces.
The generic scene kept drawing. Water compiled independently, so a later
success message alone did not establish that the scene had compiled.

The first observation was in the graphics search screen. A local repeat
with sun shadows off reproduced it in the renderer. The same pre-fix
executable gave the following results when varying just
`AURORA_PIPELINE_FOLD_MORE`.

| Requested mask | Extra groups left as uniforms | Scene |
| --- | --- | --- |
| 7f | None | Refused |
| 3f | Probes | Refused |
| 7e | Light modes | Refused |
| 7d | Sun shadow switch | Compiled |
| off | All extra groups | Compiled |

This isolates a way to avoid the failing specialization. The underlying
Apple compiler defect remains undiagnosed. The crash predates the new
texture network and is separate from the user's low-FPS tracing report.

## Change

In `crates/aurora-render/src/pipeline_fold.rs`, `scene_groups` excludes
only bit 0x02 when the macOS frame has `params.z == 0`. The shader reads
the disabled shadow switch from the uniform. The mask is applied before
constructing the cache key, pruning the shader and emitting constants.
Enabled shadows, water, non-Mac builds and the existing fallback retain
their previous behaviour. No graphics preset or shadow setting changes.

## Reproduction and checks

Use the default development profile and a fresh temporary HOME for each
run. The example uses a world texture so that the test can finish when
macOS supplies no drawable to the window. A single isolated capture may
never hold the switches for the required 15 rendered frames.

```sh
out=$(mktemp -d) || exit 1
HOME="$out" AURORA_DEMO=1 AURORA_DEMO_MEDIA_PACK=declined \
  RUST_LOG=warn,aurora_render=info,aurora_viewer::frame_profile=info \
  AURORA_PROFILE=1 AURORA_DEMO_OPTIONS=graphics:search=neural \
  AURORA_DEMO_STUDIO_LIGHT=2 AURORA_WINDOW_SIZE=640,400 AURORA_FPS_LIMIT=60 \
  AURORA_DEMO_RENDER_TEXTURE=1 AURORA_CAPTURE="$out/scene.png" \
  AURORA_CAPTURE_FRAMES="$(seq -s, 150 179),500" AURORA_CAPTURE_EXIT=1 \
  target/debug/aurora-viewer --language en \
  --title "Test metal-fold [AUTOMATION - DO NOT TOUCH]" >"$out/run.log" 2>&1
```

Confirm `shader prune: scene folded` followed by a completed set without
a refusal, invalid pipeline, XPC error or black image. Check water separately.
On this machine the requested small window produced 800 × 560 captures.
At frame 500 the mean absolute difference between pre-fix and fixed RGB
was 0.64/255. The split, geometry and shading remained visible. Moving
particles differ between runs. This comparison is not a speed measurement.

The default and the reduced shader paths (`AURORA_SHADER_PATHS=1`,
captures 510 through 536 and 800) compiled. Low, Medium and High also
compiled in separate runs at 1280 × 800 with captures 150 through 171,
480, 520 and 640. The log showed shadows off for Low and Medium and on
for High. The unit test exercises every group mask, both platforms and
the cache key for a change of shadow state. Live preset switching on
the grid remains a human check.
