# MetalFX stutter in the outfit portrait studio

## Human report

The separately installed MetalFX dev build at `1de8986f7` performed roughly
like FSR in busy regions. Native rendering was slower with multiple
anti-aliasing choices. Reconstruction quality changed frame rate in full
screen. In a window the change was hard to see. This is an observation to
recheck with effective drawable/input dimensions, present mode, display
refresh and FPS caps recorded in both display modes. The report also
described severe camera stutter with the outfit background removed.

## Offline reproduction on M3 Max

Use an isolated demo profile, `AURORA_DEMO=1`, the High graphics preset and
`AURORA_PROFILE=1`. Use the same output dimensions, 60 FPS cap and Quality
(`AURORA_FSR_QUALITY=1`) in both runs. Choose `AURORA_AA=8` for MetalFX
and `AURORA_AA=7` for FSR. Close each run before the next.

- Viewfinder only at 1200 × 720: `AURORA_DEMO_SNAPSHOT=viewfinder`,
  `AURORA_DEMO_ISOLATE=own` and `AURORA_DEMO_CAMERA=drift,600,505,100`.
  The empty live background reached the 60 FPS cap with both methods after
  the transition. Keep `own-opaque` as a separate control, since drawing the
  sky and ground changes the GPU workload. This capped demo does not establish
  throughput equivalence.
- Outfit studio at 1920 × 1080: `AURORA_DEMO_APPEARANCE=portrait` and
  `AURORA_DEMO_CAMERA=drift,960,760,100`. The studio's default backdrop
  isolates the avatar and shows the checkerboard in the live view. Take
  `AURORA_CAPTURE_FRAMES=900,1200` for the comparison. The studio requests a
  256 × 256 preview every 250 ms while the camera is changing. Each preview
  switches to its own targets and back to the main view. The first run's log
  records two new MetalFX scalers per preview, one at the photo size and
  one at 1280 × 720 to 1920 × 1080.

| Baseline, studio open | Median FPS | Median of per-second max frame times | Worst frame time | Preview rebuilds |
| --- | ---: | ---: | ---: | ---: |
| FSR Quality | 59.1 | 31.16 ms | 42.44 ms | 16 |
| MetalFX Quality | 48.0 | 207.98 ms | 368.84 ms | 36 |

These are one-run diagnostic samples with a cap. Preview requests are
wall-clock based, so their totals also depend on how long it takes to reach
the same final demo frame. Use frame-time peaks for the symptom.

## First correction

Defer the studio thumbnail until the camera has settled for 250 ms. The
live scene can still respond to camera input. Refresh the thumbnail once the
camera stops and continue the existing one-second cadence for idle animation
and asynchronous outfit loading. An explicit photo still takes priority.

The corrected dev build completed the same two demos with no logged renderer
errors. Compare samples from opening the studio at frame 600 to releasing
the camera at frame 1201.

| Corrected, studio open | Median FPS | Median of per-second max frame times | Worst frame time | Preview rebuilds |
| --- | ---: | ---: | ---: | ---: |
| FSR Quality | 60.0 | 16.71 ms | 41.45 ms | 1 |
| MetalFX Quality | 59.9 | 16.74 ms | 217.24 ms | 5 |

The fixed run continued to frame 1480. The first logged MetalFX preview
completion came about 0.48 seconds after camera release, including the
settle wait and capture work. The end frame visibly shows the refreshed
thumbnail and the isolated live avatar. The median per-second maximum
after release was still 211.68 ms with MetalFX, with a worst frame of
227.63 ms. The fix reduces the frequency of hitches during motion, while
the scaler creation cost is still present. A wider or faster grid scene
and a full-screen test remain human validation.

Repeated previews at rest and explicit photos still rebuild the renderer's
targets. If the remaining spikes affect photography, preserve the window's
MetalFX scaler across preview captures and verify GPU completion and memory
accounting on the same device. The first change does not alter the alpha
compositor or the user's display settings.
