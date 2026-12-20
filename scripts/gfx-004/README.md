# GFX-004 offline experiments

## Studio lighting

Train the camera-relative lighting network with `python3 -B scripts/gfx-004/studio.py`
from the repository root using CPU PyTorch. See [model and controls](../../fork-docs/epics/apple-silicon-graphics/tasks/GFX-004/STUDIO-2026-12-13.md).

The same CPU environment can run `materials.py` (panel reflections and texture
correction), `volume.py` (local light visibility) and `relief.py` (microrelief).
They print the frozen shader functions and held-out errors. The runtime needs
only the embedded shader constants. See the [surface detail comparison](../../fork-docs/epics/apple-silicon-graphics/tasks/GFX-004/RELIEF-2026-12-13.md).

## Moving shadows

Run `python3 -B scripts/gfx-004/occlusion.py` with CPU PyTorch to retrain
the optional macOS filter. See [results and launch instructions](../../fork-docs/epics/apple-silicon-graphics/tasks/GFX-004/OCCLUSION-2026-12-13.md).

## Synthetic neural lighting on Apple Silicon

From the repository root in an isolated Python environment run
`python3 -B scripts/gfx-004/neural_lighting.py`. Tested on macOS with Python
3.13, torch 2.15.0 with MPS and compile_shader, numpy 2.5.5 and Pillow 13.
Keep assertions enabled. No downloads or viewer launch are needed once
dependencies are installed. Each run regenerates synthetic buffers, trains
two models locally, checks the CPU and GPU paths and measures Metal.

Ignored `.scratch/neural-lighting/` contains the split, NPZ buffers,
two state dictionaries, results.json and review strips. Left to right
the strips show input, center, four, learned, corrected, nine and reference.
See [measurements](../../fork-docs/epics/apple-silicon-graphics/tasks/GFX-004/PANEL-2026-12-13.md).

## Isolated generative still-image experiment

This harness uses MLX-DLSS's actual stateless neural-rendering transformer on
the Apple GPU. It does not integrate with Aurora's renderer. There is no
upscaler, frame generation, denoiser or fabricated model fallback. Only a
completed actual model run can produce the comparison panels.

The [experiment record](../../fork-docs/epics/apple-silicon-graphics/tasks/GFX-004/EXPERIMENT-2026-11-30.md)
states what has actually run and the remaining model-use gate. Source code
availability alone does not authorize model extraction or use. No vendor
binary or weights are obtained by `prepare`.

## Prepare

Run from the task worktree. Python 3.13, Apple Silicon, macOS 14+ and Swift
6.2+ are required by this adapter and its dependencies; this task tested the
versions in the record. Xcode's Metal Toolchain must be present.

```sh
python3 -m venv .scratch/gfx-004/venv
.scratch/gfx-004/venv/bin/pip install -r scripts/gfx-004/requirements.txt
python3 scripts/gfx-004/experiment.py prepare
swift build --package-path .scratch/gfx-004/runtime -c release --jobs 2
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py probe
```

`prepare` pins MLX-DLSS to `e6e030caabe5f023bf367dd8328718f7ef8fcf3e`.
MLX Swift is pinned to 0.33.0; the versioned `Package.resolved` also locks
the transitive Swift Numerics revision. The generated Swift package/build, Python
environment, model files and all output stay under ignored `.scratch/`.
It refuses to change a dirty or differently pinned vendor checkout.
The runtime probe only evaluates a three-element GPU sum. It is **not**
generative inference, a model benchmark or evidence of image quality.

## Capture the three inputs

Use the task-owned **dev** viewer built from this worktree, including its
small `AURORA_DEMO_GFX004` capture-defaults hook, with the
repository's normal build gate and pinned Rust. Do not use another task's
binary/target or replace the installed viewer. No Rust source changed here;
one preparation build is sufficient. Then run these sequentially:

```sh
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py capture interior
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py capture exterior
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py capture avatar
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py image-controls
```

Each launch has `AURORA_DEMO=1`, its own `Test gfx-004-… [AUTOMATION - DO NOT TOUCH]`
title, a 1280 × 800 window, fixed orbit, high preset, SMAA, 100% render scale,
2048 MB texture budget, unlimited avatar complexity, profiling and a 60 FPS
cap. These are launch options; do not edit shared Preferences. The photo
scenario saves a **512 × 320** world-only PNG at frame 720; a frame-1100
screen capture ends the process. The script never resizes a capture.

The interior is Aurora's red/green bounce corner and white box; the exterior
contains procedural PBR metal spheres/roughness and patterned panels; the
avatar uses synthetic classic skin bakes and procedural strand cards. They
are renderer fixtures, not residents' assets. Check the images before using
them: an obscured, simplified or badly framed avatar is not a valid skin test.
The capture manifests preserve launch options, source commit and image SHA-256.
Raw logs may contain local paths and remain ignored.

The independent image control decodes and re-encodes each fixture using the
same ImageIO/sRGB path as inference, and checks RGB bytes with Pillow. It
creates no model result. Its output folder is separate from actual runs.

## Execute once a permitted model is supplied

Supply the **directory** `NeuralRendering-Small.dlssmodel`, containing its
manifest and safetensors, produced by the pinned MLX-DLSS tools from an
authorized `nvngx_dlssnr.dll` 310.9.16.0. The acquisition and permitted-use
provenance must first be resolved in the experiment record. Do not assume
that possession or acceptance of the SDK EULA authorizes extraction.

The upstream documented conversion command is `mlxdlss-weights all
nvngx_dlssnr.dll weights/`, using its optional Python package. This harness
does not invoke extraction, accept terms, redistribute models or install a
model into the viewer. No frame-generation or SR model is needed.

Put the permitted package under `.scratch/gfx-004/models/`, or supply an
existing permitted package by absolute path. Then:

```sh
.scratch/gfx-004/venv/bin/python scripts/gfx-004/experiment.py run --model .scratch/gfx-004/models/NeuralRendering-Small.dlssmodel --run-name first
```

The output directory must be new. Inputs are the fixed three fixtures. The
run hashes every model file and input; processes interior, exterior, avatar
in that order with standard profile, intensity 1, style 0, tone/structure 1,
automatic mask off, noise frame 0, `metal-fused`, float16 and no history;
and retains the original 512 × 320 dimensions. No separate detail filter is
applied at unit strengths and processing scale 1.

For each case it saves actual first/warm outputs, a model-evaluated intensity-0
bypass, absolute differences, clipped differences ×4, and a three-column
comparison (original/result/difference). Mean delta/RMSE describe changes;
they do not measure perceptual quality against a ground truth. The bypass
must preserve RGB bytes; repeated still differences are reported explicitly.

## Measurement and human review

`timings.json` separates model-constructor wall time, the first call in each
case, two additional warmups and ten warm samples with one resident model.
Only the first case is the first model frame. Pipeline wall time includes
feature preparation, inference, host readback and composition; model head
timing ends after MLX's `eval(output)` and excludes the subsequent host copy.
PNG I/O and Python model hashing are outside both timings. Constructor time
is not a cold disk-cache measurement: hashing/model validation can warm it,
and lazy initialization/JIT may instead appear in the first frame.

Memory records Darwin `getrusage` process peak RSS in bytes; point samples
of `MTLDevice.currentAllocatedSize`; and MLX active/cache/peak-active allocator
bytes. They overlap on unified memory and **must not be added**. The process
peak is cumulative; MLX peak-active excludes cached buffers. These are not
system peak memory or concurrent viewer VRAM measurements. Close the demo
before timing and record other GPU load/power mode; no isolation is claimed
from the normal desktop compositor.

Show the three comparisons to the human. Review face/identity, skin, strand
edges, cutouts, patterns, geometry and material/lighting changes. Stills do
not establish flicker, motion coherence, HDR or interactive cost. Decide
whether to try a short sequence only after the still result is desirable.
No push, release, develop merge or live renderer integration is authorized.

## Alternative still experiment with public InstructPix2Pix weights

This independent PyTorch/MPS runner edits each RGB still under one fixed
lighting/material instruction. The pinned MLX-DLSS runner above continues
to require its own model. The author distributes the FP16 checkpoint on
[Hugging Face](https://huggingface.co/timbrooks/instruct-pix2pix/tree/31519b5cb02a7fd89b906d88731cd4d6a7bbf88d).
The [author's licence](https://github.com/timothybrooks/instruct-pix2pix/blob/main/LICENSE)
also points to the [Stable Diffusion model conditions](https://github.com/timothybrooks/instruct-pix2pix/blob/main/stable_diffusion/LICENSE).

From the worktree root on an Apple Silicon Mac, use the prepared
fixtures above and a new output directory. The download is public.
Keep the safety checker and load only the FP16 safetensors.

```sh
scratch=.scratch/gfx-004
rev=31519b5cb02a7fd89b906d88731cd4d6a7bbf88d
model="$scratch/models/instruct-pix2pix/$rev"
python3.13 -m venv "$scratch/pix2pix-venv"
"$scratch/pix2pix-venv/bin/python" -m pip install torch==2.15.0 torchvision==0.29.2 diffusers==0.36.0 transformers==4.57.6 accelerate==1.16.0 safetensors==0.8.0 Pillow==13.0.0
HF_HUB_DISABLE_IMPLICIT_TOKEN=1 "$scratch/pix2pix-venv/bin/hf" download timbrooks/instruct-pix2pix --revision "$rev" --include '*.fp16.safetensors' '*.json' 'tokenizer/merges.txt' 'README.md' --local-dir "$model"
HF_HUB_OFFLINE=1 "$scratch/pix2pix-venv/bin/python" scripts/gfx-004/pix2pix_stills.py --model "$model" --fixtures "$scratch/fixtures" --output "$scratch/pix2pix-review"
```

Panels show original, edited RGB and clipped absolute RGB difference ×4.
The report records the prompt, fixed CPU random seed, scheduler settings,
hashes, model load, first call per scene and three warm calls per scene.
The timer includes generation, decoding, the safety checker and MPS
synchronization. Hashing and PNG I/O are outside the timed region.
Memory figures are cumulative peak process RSS and point samples of
the Metal driver and PyTorch allocator. They overlap on unified memory.
