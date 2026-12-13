# Moving occluders and a learned indirect-light filter

The [previous panel study](PANEL-2026-12-13.md) found plain quadrature
cheaper and more accurate. This experiment instead estimates how much
to smooth light that Aurora has already gathered. The official sampling,
visibility bitmask, occlusion, material evaluation and compositing stay in
place. No frame interpolation, image generation, asset export, neural
runtime dependency or external model is involved.

## Reproduction

Run `python3 -B scripts/gfx-004/occlusion.py` from the checkout with
PyTorch 2.15.0 on CPU and assertions enabled. It writes local metrics and
the two layers to `.scratch/occlusion/results.json`. The shader stores the
25 trained coefficients rounded to six decimals. Training seed 349.
The hidden layer uses ReLU. Each direction gets its own sigmoid gate,
shared across RGB. The four gains are capped at 0.2 each. At least 20%
of the official final value remains. No history survives a camera cut.

Each 80 × 56 sequence has two planes, a moving rectangular blocker and a
uniform source. Exact projected overlap gives the clean visibility signal.
Two to sixteen frozen random visibility samples and spatial noise model a
limited sample budget. Use five intermediate passes and one final pass with
the GTAO kernel on each plane, clamping at the split. Hold out entire seeds.
Training uses 48 sequences, with a penalty on error changes between adjacent
positions. The initial model increased temporal error on the test set.
Seeds 100–111 informed the temporal loss. Seeds 301–324 are fresh confirmation.
Six positions per scene include a jump, excluded from temporal differences.

| Split and method | Light RMSE | Change in error RMSE | Jump RMSE |
| --- | ---: | ---: | ---: |
| Test, six-pass approximation | .022649 | .005919 | .022755 |
| Test, fixed mix | .019655 | .006996 | .019519 |
| Test, range weights | .019275 | .006341 | .019240 |
| Test, learned | .019222 | .006394 | .019194 |
| Confirmation, six-pass approximation | .031890 | .021073 | .031631 |
| Confirmation, fixed mix | .031478 | .023995 | .031446 |
| Confirmation, range weights | .028408 | .020662 | .028110 |
| Confirmation, learned | .026991 | .018705 | .026748 |

The learned mix reduced spatial error in all 24 confirmation scenes.
Aggregate temporal error fell 11.2% there but rose 8.0% on the test set
relative to the six-pass approximation. Both controls use the same four
extra light taps. These CPU results do not measure equal GPU time or
represent full Aurora scenes. They use scalar lighting and binary plane
boundaries. Aurora uses linear RGB luminance for the gate and rejects
three-pixel paths with a closed depth link or insufficient tap coverage.
Real motion, fine detail, isolated coloured lights and shimmer need human
review. Keep this optional until real-scene quality and cost are established.

## Viewer

The Apple Silicon build uses the official shader by default. To test the
experiment on a closed viewer, start the standard executable from Terminal
with the following per-launch overrides. The human controls any login.

```sh
AURORA_AO=gtao:2 AURORA_SSIL=1 AURORA_NEURAL_SSIL=1 "/Applications/Aurora Viewer.app/Contents/MacOS/aurora-viewer"
```

Use 0 for the neural switch to compare, or launch normally to clear all
overrides. The learned filter replaces the final SSIL dispatch only. It
does not enable indirect light, change saved preferences or alter MetalFX.
For an offline comparison see [testing](../../../../../docs/TESTING.md).

## M3 Max offline viewer smoke tests

High preset, 1920×1080 window, 60 FPS limit, fresh isolated homes,
AURORA_DEMO=1, AURORA_DEMO_BOUNCE=1, AURORA_DEMO_POS=131.5,134.5,
AURORA_AO=gtao:2, AURORA_SSIL=1, AURORA_SSIL_INTENSITY=4,
AURORA_DEMO_UI_FEATURE=off and AURORA_PROFILE=1. Switch
AURORA_NEURAL_SSIL between 0 and 1. Median of the last six one-second
reports for each run, while workspace checks were also running.

| Scene | Standard FPS | Learned FPS | Standard GPU ms | Learned GPU ms |
| --- | ---: | ---: | ---: | ---: |
| Native AA 0, stationary | 59.9 | 59.95 | 8.355 | 8.31 |
| MetalFX Quality, slow orbit | 59.8 | 58.9 | 7.985 | 8.06 |

Native captures at 700, 850 and 1050 show the lit box between coloured
walls. For the orbit use AURORA_AA=7, AURORA_METALFX=1, AURORA_FSR_QUALITY=1
and AURORA_DEMO_CAMERA=drift,835,578,12,0.35,940. Both paths reach the same
camera at 941. Captures at 680, 840 and 1010 include a post crossing the box.
An earlier neon-room zoom landed against the wall and was excluded.

The GPU figures cover entire frames. The per-pass SSAO counter read zero,
so the isolated 2 ms p95 target is unverified. A capped run with background
compilation cannot establish throughput. The in-viewer comparisons verify
operation, without a clean reference for visual superiority.

The macOS workspace check passed with 14,900 tests passed, 79 ignored
and no failures. Both WGSL variants passed Naga validation. The tracker
passed 21 tests. Human visual acceptance remains pending.
