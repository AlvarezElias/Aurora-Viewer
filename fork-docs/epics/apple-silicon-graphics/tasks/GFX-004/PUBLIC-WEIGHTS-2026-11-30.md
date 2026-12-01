# Public weights for the GFX-004 still experiment

## Model selection

The original MLX-DLSS candidate still requires the 31-block small network.
Its pinned author release supplies a converter for the Windows neural
rendering library `nvngx_dlssnr.dll` 310.9.16.0. We found no publisher
download of the converted directory with a grant for this use. Installing
DLSS on Windows does not supply an Apple checkpoint. The [original
experiment record](EXPERIMENT-2026-11-30.md) identifies the expected
directory, hash, runtime and controls. Apple's MetalFX upscaler is a
separate part of this research. [MLX-DLSS weights](https://github.com/iamwavecut/MLX-DLSS/tree/e6e030caabe5f023bf367dd8328718f7ef8fcf3e#weights) · [NVIDIA DLSS 5](https://research.nvidia.com/labs/adlr/DLSS5/) · [Apple MetalFX](https://developer.apple.com/documentation/metalfx).

RealFormer publishes game-image enhancement checkpoints labelled Apache-2.0.
Its v4 example calls the model with two inputs. Its v4 notebook requires a
third argument and reshapes features to a square. Those contracts do not
provide a reproducible 512 × 320 still comparison as published. We reviewed
the source without running its training notebook. [Model card and weights](https://huggingface.co/aoxo/RealFormer/tree/56e28d9472496bfefe0281555ac56467642b4645) · [v4 notebook](https://huggingface.co/aoxo/RealFormer/blob/56e28d9472496bfefe0281555ac56467642b4645/realformerv4.ipynb).

For the independent RGB comparison we used the author's InstructPix2Pix
checkpoint, revision `31519b5cb02a7fd89b906d88731cd4d6a7bbf88d`. The
author publishes it for image editing and documents its Stable Diffusion
v1.5 ancestry. The model card carries an MIT label and the authors also
point to CreativeML Open RAIL-M restrictions on the derived checkpoints.
This experiment used only locally generated synthetic offline images.
The download was anonymous; the four FP16 safetensors files matched their
published SHA-256 hashes. The files remain in the task's ignored model
folder. [Author checkpoint](https://huggingface.co/timbrooks/instruct-pix2pix/tree/31519b5cb02a7fd89b906d88731cd4d6a7bbf88d) · [Author licence](https://github.com/timothybrooks/instruct-pix2pix/blob/main/LICENSE) · [Base model conditions](https://github.com/timothybrooks/instruct-pix2pix/blob/main/stable_diffusion/LICENSE).

## Measurement

Apple M3 Max, 30 GPU cores and 36 GB unified memory, on AC power. The
viewer was not part of the measured process. The workspace test build
ran concurrently and the desktop compositor remained active. These are
observed process wall times under that load. The fixed 512 × 320 fixtures,
capture conditions and hashes are in the original experiment record.
No grid or resident assets were used.

[Reproduction instructions](../../../../../scripts/gfx-004/README.md#alternative-still-experiment-with-public-instructpix2pix-weights)
pin the local FP16 PyTorch/MPS pipeline and model. Model load follows file
hashing, so file cache may be warm. The same prompt, seed 1371, Euler
ancestral scheduler, 20 steps, text guidance 7.5 and image guidance 1.5
were used for all three scenes. One pipeline stayed resident. Each scene
had one initial call and three timed repeats, resetting the generator to
the same seed each time. Only the interior's first call includes first use
of the model. Panel order is original, edited, clipped absolute RGB
difference ×4. There is no temporal input, ground truth or motion estimate.

## Observed results

| Fixture | First call in scene | Median of three warm calls | Visual observation |
| --- | --- | --- | --- |
| Interior | 8.70 s | 8.09 s | The cube silhouette is preserved. The red wall turns nearly black and the broad shadow on the floor largely disappears. |
| Exterior | 8.16 s | 8.49 s | The three spheres retain their positions. Their reflections and tints change, and the studded panel acquires an irregular diamond pattern. |
| Avatar | 8.20 s | Unavailable | The model safety checker withheld the result. Facial identity, skin and strand edges could not be reviewed. |

Load time was 1.97 s. At the end of each scene, MPS reported 5.56 GiB in
driver allocations and 2.57 GiB of tensor storage. Process peak RSS was
0.42 GiB. These measures overlap and the MPS samples do not capture peak
allocations during inference. The first and last images of each reviewable
case matched pixel for pixel with the fixed seed.

The first execution saved both scene panels and stopped on the avatar.
The runner now records a withheld case explicitly. A second complete
execution with the same settings produced the table above. The initial
run had median warm times of 9.52 s and 9.91 s for the two scenes. Both
runs used the supplied safety checker and produced the same decision
on the avatar. Timing variation and the earlier run's warm caches limit
hardware comparisons.

The two review panels are included here for inspection from a clean checkout. Each shows the original, the edit and the absolute RGB difference amplified fourfold. [Interior](interior-comparison.png) · [Exterior](exterior-comparison.png).

The task worktree retains the raw `measurements.json` under its ignored
`.scratch/gfx-004/pix2pix-review/` directory. The checkpoint lives in
`.scratch/gfx-004/models/instruct-pix2pix/31519b5cb02a7fd89b906d88731cd4d6a7bbf88d/`.
See the reproduction instructions to regenerate these files on another Mac.

**Decision:** stop this candidate before motion or viewer integration.
It alters authored colours and patterns and needs seconds per still.
The two panels remain available for human review as offline edits.
MLX-DLSS model performance, face fidelity and temporal coherence remain open.

## Camera controls test repair

The camera label layout test mixed an owned, interpolated focal-length
label with borrowed static translations. It now keeps the formatted string
alive and borrows it throughout the bounds checks. The lens-menu test
expected an owned string from every match arm and now converts the default
label at that call site. Both changes are confined to tests.

On this Mac, `pwsh -NoProfile -File scripts/check.ps1` exited successfully.
Formatting, workspace Clippy, the two camera tests and the complete workspace
test run passed: 11,553 passed, 0 failed, 62 ignored. The script used
PowerShell 7 for its local parser check. The full local log is
`.scratch/gfx-004/check-followup.log`.
