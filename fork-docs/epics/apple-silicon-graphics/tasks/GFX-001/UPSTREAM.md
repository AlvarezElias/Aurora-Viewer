# Outfit portrait stalls · upstream assessment

Reviewed 2026-12-13 against [official main at 9452ca6db](https://github.com/Aurora-Viewer/Aurora-Viewer/tree/9452ca6db5beb02390b864a5a9c9702923ef723d).
No upstream issue, PR or validation is claimed here.

**Recommendation:** reproduce the portrait workload on current official
main before proposing a change. The portable candidate is the scheduling
policy in `b09b287bb`. The two-context implementation in `feac3f050` belongs
to the personal renderer. A direct cherry-pick would assume the wrong API.

## What differs

- In the fork, MetalFX is AA 8. A 256 × 256 portrait used to instantiate
  a native scaler for the thumbnail and another for the window. The
  [paired M3 Max experiment](SCALER-REUSE-2026-12-13.md) counted 43
  initializations for 21 snapshots before reuse, then two for 20. The
  worst still-camera frame fell from 160.70 to 16.75 ms with about 7 MiB
  more sampled device usage. The first preview still reached 70.28 ms.
  These measurements apply to the feature checkout only.
- Official [#5856](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5856)
  added MetalFX through FSR. [#5988](https://github.com/Aurora-Viewer/Aurora-Viewer/pull/5988)
  added an optional reactive mask. In
  [Maker::scaler](https://github.com/Aurora-Viewer/Aurora-Viewer/blob/9452ca6db5beb02390b864a5a9c9702923ef723d/crates/aurora-render/src/metalfx.rs#L257-L302)
  a worker prepares the scaler and matching input size, output size and
  reactive mode reuse it. In
  [follow_metalfx](https://github.com/Aurora-Viewer/Aurora-Viewer/blob/9452ca6db5beb02390b864a5a9c9702923ef723d/crates/aurora-render/src/renderer.rs#L11531-L11608)
  snapshot targets are excluded. Ordinary frames call this before
  `begin_snapshot`. The snapshot rebuilds targets and returns to the window
  through `release_snapshot`. Count native scaler creation separately from
  reattaching textures and rebuilding TAA/FSR. A new bind group alone does
  not establish that a new native scaler was created.
- The official [portrait timer](https://github.com/Aurora-Viewer/Aurora-Viewer/blob/9452ca6db5beb02390b864a5a9c9702923ef723d/crates/aurora-viewer/src/app/outfit_portrait.rs#L354-L373)
  still permits a preview every 250 ms while moving and every second at
  rest. The fork waits for 250 ms of stillness after significant movement or
  reframing. During continuous motion the thumbnail can lag until the user
  stops. An explicit shot remains immediate. Confirm this trade-off with
  maintainers and the human.

## Reproduction on the official tree

1. Refresh upstream and check for existing work. Use a new worktree and a
   clean branch from current official main. Review the current renderer,
   portrait scheduler, testing guide and repository rules. Never merge
   personal develop or the entire feature branch into an official PR.
2. Use an isolated offline demo, dev profile, High preset, 1920 × 1080,
   60 FPS and Quality. On the reviewed official revision use
   `AURORA_AA=7`, `AURORA_FSR_QUALITY=1`, `AURORA_METALFX_REACTIVE=0`
   and compare `AURORA_METALFX=0` and `1`. Verify which path actually draws.
   Keep interpolation off. Use `AURORA_DEMO=1`,
   `AURORA_DEMO_MEDIA_PACK=declined`, `AURORA_DEMO_APPEARANCE=portrait`,
   `AURORA_DEMO_CAMERA=drift,960,760,100`, `AURORA_PROFILE=1` and
   `AURORA_CAPTURE_FRAMES=900,1200,1800` with a unique capture path,
   automation title and capture exit. Follow the [paired method](SCALER-REUSE-2026-12-13.md).
3. Confirm the camera actually moves in the studio. Measure moving and
   stationary intervals separately. Report frame-time distribution,
   worst frames, previews, scaler starts, target allocations, memory and
   display settings. Compare the first thumbnail separately. Repeat with
   reactive mode enabled on supported systems. Inspect cutout edges,
   animation, late outfit loads, reframe, manual shots and cancellation.
4. If only motion stalls, adapt the timer and tests from
   `git show b09b287bb -- crates/aurora-viewer/src/app/outfit_portrait.rs`.
   Check the 250 ms boundary, one-second idle cadence and shot priority.
   If idle stalls persist, profile the expensive step before proposing
   a separate renderer fix. Respect the existing worker, FSR fallback,
   reactive key, resource lifetimes, memory refusal and snapshot paths.
   If neither reproduces, keep the evidence on the fork and stop.
5. Run the current full checks, compare captures, and obtain human
   acceptance in a busy scene, windowed and fullscreen, before an upstream
   PR. Include only applicable code, tests and official task notes. Keep
   fork documentation, settings, probes and unrelated features out.

## Next official synchronization of the fork

Expect overlapping MetalFX modules. Decide which implementation to keep
before merging a newer official baseline. Map the fork's saved AA 8 and
quality to the official FSR plus MetalFX settings if adopting that path.
Keep DLSS, the fallback and demo switch semantics intact. Retest saved
profiles and the portrait before retiring either implementation.
