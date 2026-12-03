# GFX-004 follow-up — geometry-guided neural lighting

The goal is to improve the appearance of dynamic Aurora scenes while retaining
their authored surfaces. The starting experiment is a learned lighting pass
limited to one component, such as near-field indirect diffuse light. Evaluate
it on synthetic content before an in-viewer toggle or any weight distribution.

## Model options

- [NVIDIA DLSS 5](https://research.nvidia.com/labs/adlr/DLSS5/) is a relevant
  architecture reference for geometry-guided generative lighting and materials.
  The official runtime targets GeForce RTX 50. The [MLX-DLSS port](https://github.com/iamwavecut/MLX-DLSS#weights)
  still needs vendor weights with documented permitted use. Its publisher
  reports 9.9–10.2 input frames per second for the small 1080p model on an M2
  Max (about 98–101 ms per input frame on that video workflow). This is not
  an Aurora or M3 Max measurement.
- [LiveLight](https://github.com/mayuelala/LiveLight#-weights) supplies
  relighting checkpoints plus a pipeline with several separately obtained
  dependencies. The released pipeline targets CUDA. The [paper](https://arxiv.org/html/2608.01771v1)
  reports 15.78 FPS (about 63 ms per output at steady state) and discusses loss
  of distant facial detail, small text and accessories. The project reports
  253 ms latency with the standard VAE. Keep it as an offline image-quality
  reference pending review of the component weight terms, with no assumption
  about performance on an M3 Max.
- [Apple's Metal neural-rendering examples](https://developer.apple.com/videos/play/wwdc2026/359/)
  illustrate how to train a small network for one pass and encode it with
  rendering. The M5/A19 neural-accelerator example does not establish M3
  performance. [Open Image Denoise](https://www.openimagedenoise.org/documentation.html)
  has built-in weights and a Metal backend, but its ray-tracing denoising
  scope belongs in GFX-003. It neither relights rasterized scenes nor
  synthesizes materials.

## Small-model prototype

1. Produce paired offline samples from original synthetic assets. Capture
   linear HDR, layer albedo, normal, depth, coverage and motion for each
   sample. Generate a reference for indirect diffuse with converged rendering
   of the same camera, geometry and lighting. Hold out complete scenes and
   camera paths rather than adjacent frames of the training sequence.
2. Train a compact convolutional model at quarter pixel count to predict a
   bounded lighting residual. Compose it in linear HDR before tone mapping.
   Preserve source alpha, detail and specular values in the compositor.
   Evaluate an equivalent non-learned baseline at the same budget and use
   Aurora's own masks to leave UI and unlit material untouched.
3. Benchmark neutral, moving and cut cameras on M3 Max. Measure GPU time
   for preparation, inference and composite, warm and cold startup and peak
   unified memory. Inspect faces, fabric, signs, glass and transparent
   cutouts in the held-out sequence. Compare temporal consistency as well
   as single-frame quality. Retain an immediate off switch for any later
   in-viewer experiment.

A 60 FPS frame budget is 16.67 ms and a 30 FPS budget is 33.33 ms. Set an
initial acceptance target of at most 2 ms p95 incremental GPU time for
the whole experiment at 1080p output on the M3 Max, or a measured net
savings when it replaces a pass. This is an engineering target, not a
measured cost. At a base 11 FPS, an additional synchronous 100 ms would
yield about 5.2 real FPS if it ran serially and displaced no other work.
Training compute, model memory, actual inference cost and product-quality
coverage remain to be measured. Use original synthetic assets and
locally trained weights so the bounded prototype does not depend on
extracted weights.

Frame generation is independent. It can interpolate presentation frames
between rendered frames. It does not make the neural lighting stage finish
earlier, update the scene simulation sooner, or fix a slow base frame rate.
Leave it off when evaluating the neural pass.
