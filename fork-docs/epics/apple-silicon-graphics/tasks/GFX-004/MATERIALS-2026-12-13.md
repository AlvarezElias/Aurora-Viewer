# Studio reflections and material detail on Apple Silicon

Use Graphics › Image › Neural rendering › Neural studio lighting.
The same switch, split view and strength control now cover three effects.
The original diffuse contribution runs at 34% of its earlier value to keep
bright walls and floors from overwhelming finer details.

## What the light reflects

Three virtual softboxes follow the camera. The reflected view vector in the
normal-mapped surface determines which panel appears. A small network
predicts each panel's response to angular distance and roughness. PBR uses
the existing environment BRDF, metal tint, material occlusion and specular
visibility. Legacy glossy surfaces use their specular colour and gloss.
A fully rough surface or a plain legacy wall gets no panel highlight.
Scene reflections still come from the viewer's probes, mirrors and enabled
screen or ray effects. The studio adds no rays or history buffers.

## What happens to a face or a jacket

The object shader samples the original texture and four neighbours at the
same mip before tint and lighting. A second network estimates lost luminance
contrast from curvature, slope and the difference between axes. The bounded
residual scales RGB together and leaves alpha alone. It fades on strong
edges, skips alpha discontinuities and leaves uniform texels unchanged.
Rigged meshes and anchored attachments receive the full correction.
Other textured objects receive 70%. Fullbright, emissive masks, HUD and
reflection captures bypass the detail pass. The filter does not identify
skin, change facial features, create pores, recover missing assets or edit
the source textures. Eye, hair and fabric detail depends on the supplied
texture, shading and resolution. Look for shimmer on fine moving patterns.

## Reproducing the fits

Run `python scripts/gfx-004/materials.py` with CPU PyTorch. Both networks
have eight hidden ReLU units. The script prints the frozen shader functions.
Training uses generated signals only. On 4,096 held-out samples the panel
response had mean absolute error 0.01434. On synthetic opaque grey patterns,
the mean absolute luminance error fell from 0.06768 to 0.05300 with the
85% worn setting. This measures reconstruction of the synthetic filter
target, not perceived quality on real avatars.

## Offline checks on macOS

At 1280×800, High, SMAA, 60 FPS cap, ray tracing off, capture frame 780
with `AURORA_DEMO_UI_FEATURE=off` and `AURORA_DEMO_GFX004=1`.
On the PBR metal demo the warm highlight widens and fades across the three
spheres. The occlusion mask stays dark outside the disc. Across the last
six one-second profiler reports, median GPU time was 6.69 ms off and
6.77 ms on, at 57.7 and 57.35 FPS respectively. These capped single runs
on a development machine are a smoke test only.

With classic bakes and time of day 2, the split's left half differed from
off by 0.08/255 mean absolute RGB, the right from on by 0.54/255
(excluding 20 pixels either side of centre). The portrait-face fixture
shows warmer cheek shading and keeps the strand cutouts. Its synthetic
bake is smooth and cannot validate pores or real garments. Human review
of mesh heads, hair, patterned outfits and jewellery in motion remains open.
