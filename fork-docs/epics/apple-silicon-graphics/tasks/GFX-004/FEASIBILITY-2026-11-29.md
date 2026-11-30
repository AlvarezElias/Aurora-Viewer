# Neural rendering on the M3 Max — feasibility review

[Epic](../../README.md) · [GFX-004](README.md) · [Original analysis](../../ANALYSIS.md)

External sources rechecked on **2026-11-29**. No model was installed or executed for this documentation update. The following verdict is an engineering assessment, not a local benchmark or a distribution approval.

## Answer for Aurora

**An experimental Mac appearance-enhancement path is plausible. A useful real-time DLSS 5 equivalent on this M3 Max is not established.** MetalFX reconstruction and denoising do different work from generative changes to lighting, skin and materials. Completing GFX-001 through GFX-003 is not a prerequisite for an offline GFX-004 comparison, and does not automatically deliver that effect.

| Route | Evidence | Assessment for this fork |
| --- | --- | --- |
| NVIDIA's official DLSS 5 generative path on Apple GPU | Official launch targets GeForce RTX 50 and GeForce NOW; no native Apple-GPU runtime was identified in the reviewed material | No supported native Mac integration established; cloud streaming does not supply a local Aurora renderer |
| MetalFX temporal reconstruction (GFX-001) | Native viewer path and local bounded measurements exist | Feasible implementation, benefit unproven; no generative material/lighting transformation |
| MetalFX frame interpolation (GFX-002) | Native API researched, task unstarted | Separate smoothness investigation; cannot substitute for GFX-004 |
| MetalFX denoising (GFX-003) | Device and inference work; two SSIL candidates failed quality gates | Do not integrate these candidates; another effect/input design remains investigable |
| MLX/Metal generative inference (GFX-004) | Community library and Mac consumers exist; local Aurora execution absent | Worth a bounded offline evaluation once model use is resolved; interactive cost and fidelity remain unknown |
| Own Apple-platform model | Apple describes native ML integration mechanisms | Longer research path needing a suitable model, data, training/conversion and validation; no ready-made DLSS 5 replacement established |

NVIDIA describes DLSS 5's **3D-Guided Neural Rendering** as a generative appearance feature, distinct from its existing super resolution, Ray Reconstruction and frame generation. Its [official launch page](https://www.nvidia.com/en-us/geforce/news/dlss-5-3d-guided-neural-rendering/) names RTX 50 support and GeForce NOW. Aurora's new optional NVIDIA paths are a separate implementation for RTX users, not proof of Mac support or of the generative feature.

Apple's [neural rendering session](https://developer.apple.com/videos/play/wwdc2026/359/) separates MetalFX denoising, custom networks and small networks in shaders. Those tools make research possible; they do not supply a pretrained generative relighting model for Aurora. Device/OS support must be checked per API. GFX-003's successful M3 Max native probe proves that API's availability, not image quality or performance of an unrelated model.

## Community route and current limits

[MLX-DLSS](https://github.com/iamwavecut/MLX-DLSS) is explicitly an experimental implementation, not NVIDIA's product or a game integration. Its Apple path uses MLX/Metal, with image/video and library interfaces. Its 2026-11-23 update moves to MLX 0.33 and adds detection/benchmarking of newer GPU Neural Accelerators. That update does not establish an M3 Max speedup. The smaller model has no matching NVIDIA parity measurement in the reviewed README.

The source is Apache-2.0; extracted model data retains vendor terms and the project says it must not be redistributed. Source availability does not settle permission to use, extract or distribute the model in Aurora. This review grants none. Keep vendor binaries and model data outside Git and out of viewer packages; determine the permitted experiment before acquiring or loading them.

The [Mac overlay validation](https://github.com/gtrg55/dlss5-macos-overlay/blob/main/docs/VALIDATION.md) is useful evidence of a separate capture/inference/composition route. It reports about 29.98 ms after warmup on an M4 Max for a synthetic 960 × 540 input reduced to 512 × 288, excluding capture and display. HDR, extended real-game behavior, faces and fast motion remain limited or untested there. Its later prepared local builds embed a model; do not infer distribution permission from that packaging choice. No overlay was installed here.

## Performance evidence and budget

These figures are the authors' reports on other hardware. They are not Aurora FPS, an M3 Max prediction or a comparison with our GFX-001 timings.

| Workload | Device | Reported result | Limit |
| --- | --- | --- | --- |
| Small network alone, warm, 1088 × 1920 | M2 Max, 38 GPU cores | 64.6–65.6 ms per evaluation | Network timing; excludes the complete viewer |
| 60 temporal 1080p video frames | Same author's M2 Max setup | 5.91–6.05 seconds | Whole video command; not live display cadence |
| Reduced-resolution overlay pattern | M4 Max, 128 GB | 29.98 ms, 33.36 processed frames/s | Capture and presentation excluded |

Sources: [MLX-DLSS performance](https://github.com/iamwavecut/MLX-DLSS/blob/main/docs/embedding.md#performance) and [overlay validation](https://github.com/gtrg55/dlss5-macos-overlay/blob/main/docs/VALIDATION.md#performance). The MLX record also reports unsuccessful isolated ANE probes and measurable error from reusing temporal features; neither establishes a free accelerator offload or safe frame skipping.

**Engineering inference:** a complete 60 FPS frame has about 16.7 ms; 30 FPS has 33.3 ms. These external costs make full-resolution live enhancement a substantial budget risk before Aurora's rendering is added. Direct textures could remove capture/flow overhead, but cannot be assumed to remove model cost. Lower resolution or cadence needs its own quality and latency gate. An M3 Max's existing Neural Engine is not evidence that the GPU Neural Accelerator path advertised for newer chips applies to it.

## Smallest useful next experiment

1. Establish allowed model use and choose the exact source revision, backend, model and output contract. Do not bundle weights.
2. Capture only synthetic offline demo stills: avatar-like skin/hair, indoor/outdoor light, reflective and emissive materials, text and patterned clothing. Save original and processed views with an immediate bypass.
3. Record warm/cold inference, peak memory and visual fidelity on the exact M3 Max. Define acceptable appearance changes with the human; skin identity, lettering and patterns must be reviewed explicitly.
4. If the still result is useful, test camera motion, deformation, disocclusion and history resets in a bounded sequence. Keep UI, names, cursor and HUD outside processing.
5. Only then evaluate a live GPU bridge and concurrent renderer load, including p95/p99 frame time, rendered/presented rates, latency and memory. A photo/video-only outcome is valid if live cost is too high.

This feasibility review originally authorized documentation only. The later [2026-11-30 handoff](HANDOFF-2026-11-30.md) authorizes the bounded still-image experiment. No forecast of FPS or completion date is justified. Preserve creator permissions on every snapshot/export path and keep enhancement entirely local, with no proprietary data or viewer-specific signals written to shared grid assets.
