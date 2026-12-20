# Apple Silicon graphics handoff

Updated 2026-12-13. Start here when resuming the graphics work in a new
session. Use `git worktree list` to locate the checkouts and verify their heads.
The commits below identify the tested work even if the branches advance.

## Status and what to resume

| Track | Current evidence | Next action |
| --- | --- | --- |
| GFX-001, temporal MetalFX | [Official renderer and fork preview delay](tasks/GFX-001/OFFICIAL-2026-12-13.md) | Human portrait and fullscreen retest. |
| [GFX-002, frame interpolation](tasks/GFX-002/README.md) | Design only. Rendered and presented FPS are separate. | Resume only as a separate presentation task. It is independent of neural lighting. |
| [GFX-003, lighting denoising](tasks/GFX-003/README.md) | Two SSIL candidates exceeded the baseline filter's error. Study branch `codex/gfx-003-upstream-validation`. | Resume only with a different hypothesis and a named signal to denoise. |
| [GFX-004](tasks/GFX-004/README.md) | [Avatar surface detail](tasks/GFX-004/RELIEF-2026-12-13.md) on `codex/neural-lighting`. The original studio and indirect-light options are on personal develop. | Compare motion and material fidelity, then isolate the tracing slowdown. |

### GFX-001 evidence and build

Use the official renderer on personal develop. The fork retains camera
settling and migrates legacy AA 8 to AA 7 with MetalFX. Demo switch 10
selects MetalFX. See the [comparison](tasks/GFX-001/OFFICIAL-2026-12-13.md)
and [upstream scope](tasks/GFX-001/UPSTREAM.md). The former implementation
remains on feat/gfx-001-metalfx at feac3f050.

### GFX-004 evidence

- `aead6dae1` is the diffuse studio integration. The first human trial
  reported a brightness increase. `bcd884b27` adds learned softbox
  reflections and texture detail on the local branch. The follow-up uses
  nearby depth and surface orientation to shape the light on avatars.
  The next local build uses system and mesh bake channels to guide detail,
  with a deterministic portrait orbit. Check dark skin, ink, hair and eye
  glints at multiple distances. The reference still exceeds this model.
- Keep the avatar's face, shape, expression, colours and distinguishing marks.
  [Material goals and test cases](tasks/GFX-004/AVATAR-2026-12-13.md) separate current behaviour from
  proposals for finer detail. Face replacement is out of scope.
- [Metal compilation](METAL-FOLD-2026-12-13.md) failed with shadows off before the
  material changes. The local workaround preserves the other optimizations.
  The separate wall-reflection and 4 FPS report remains unconfirmed.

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
