"""Offline synthetic one-bounce experiment. No viewer assets or downloaded weights."""
import json
import math
from pathlib import Path
import time

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

OUT = Path(".scratch/neural-lighting")
TRAIN = tuple(range(16))
TEST = (101, 203, 307)
CONFIRM = (401, 509, 617)
SEED = 491
H, W = 96, 160


def scene(seed, offset, previous, height=H, width=W):
    """Orthographic view of a rippled fabric under a diffuse reflecting panel."""
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[:height, :width].astype(np.float32)
    x = (x + offset - width / 2) * 3 / width
    y = (y - height / 2) * 3 / width
    freq = rng.uniform(3, 9)
    phase = rng.uniform(-math.pi, math.pi)
    z = 0.05 * np.sin(freq*x + phase) * np.cos(5*y)
    nx = -0.05 * freq * np.cos(freq*x + phase) * np.cos(5*y)
    ny = 0.25 * np.sin(freq*x + phase) * np.sin(5*y)
    normal = np.stack([nx, ny, np.ones_like(x)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    color = rng.uniform(.15, .85, 3).astype('f')
    weave = ((np.floor(13*x) + np.floor(13*y)) % 2)[..., None]
    albedo = color * (.62 + .38 * weave)
    specular = .85 * np.maximum(normal[..., 2:3], 0)**90
    hdr = albedo * (.18 + .25 * normal[..., 2:3]) + specular
    # Protected proxies for emissive signage, partial coverage and holes.
    coverage = np.where((x > .87) & (y < -.25), .45, 1.).astype('f')
    coverage[(x+.96)**2 + (y-.45)**2 < .035] = 0
    unlit = (abs(x) < .36) & (abs(y+.58) < .09)
    hdr[unlit] = [2., .25, .04]
    eligible = (coverage == 1) & ~unlit
    motion = np.zeros_like(normal[..., :2])
    motion[..., 0] = offset - previous  # current to previous in pixels
    # An auxiliary diffuse reflector, outside the camera frustum in depth.
    # Radiance equals its albedo times incoming irradiance divided by pi.
    panel = rng.uniform(.15, 1.4, 3).astype('f')
    dx, dy = rng.uniform(-.8, .8) - x, rng.uniform(-.4, .4) - y
    dz = rng.uniform(.42, 1.55) - z
    a, b = rng.uniform(.2, .78, 2)
    geom = np.stack([dx/dz, dy/dz, a/dz, b/dz], -1)
    return dict(hdr=hdr, albedo=albedo, normal=normal, depth=2-z, motion=motion,
                coverage=coverage, eligible=eligible, specular=specular,
                panel=panel, geom=geom)


def integrate(s, order):
    """Diffuse form factor with Gauss-Legendre integration on the panel."""
    nodes, weights = np.polynomial.legendre.leggauss(order)
    dx, dy, a, b = s["geom"].transpose(2, 0, 1)
    nx, ny, nz = s["normal"].transpose(2, 0, 1)
    total = np.zeros_like(dx)
    for i, u in enumerate(nodes.astype('f')):
        x = dx + a*u
        for j, v in enumerate(nodes.astype('f')):
            y = dy + b*v
            cosine = np.maximum(nx*x + ny*y + nz, 0)
            total += (weights[i]*weights[j]) * cosine / (1 + x*x + y*y)**2
    return (total * a*b/math.pi)[..., None].astype('f')


def generate():
    OUT.mkdir(parents=True, exist_ok=True)
    assert len(set(TRAIN + TEST + CONFIRM)) == len(TRAIN + TEST + CONFIRM)
    convergence = []
    for seed in TRAIN + TEST + CONFIRM:
        path = [0, 2] if seed in TRAIN else [0, 0, 1, 2, 3, -13, -12]
        for frame, offset in enumerate(path):
            s = scene(seed, offset, path[max(0, frame-1)])
            ref = integrate(s, 24)
            if frame == 0:
                convergence.append(float(abs(ref-integrate(s, 40)).mean()))
            assert np.isfinite(ref).all() and 0 <= ref.min() <= ref.max() <= 1.001
            np.savez(OUT / f"{seed}-{frame}.npz", **s, reference=ref,
                     coarse=integrate(s, 1), four=integrate(s, 2), nine=integrate(s, 3))
    print("Maximum per-scene mean reference discrepancy (24 vs 40)", max(convergence))
    assert max(convergence) < .0001
    (OUT / "split.json").write_text(json.dumps(dict(train=TRAIN, test=TEST, confirm=CONFIRM,
        reference_mae=max(convergence)), indent=2))


def load(seed, frame):
    with np.load(OUT / f"{seed}-{frame}.npz") as data:
        return {k: torch.from_numpy(data[k]).float() for k in data.files}


def features(s, base='coarse'):
    # Per-pixel linear layers are shared 1x1 convolutions in channels-last layout.
    return torch.cat((s['geom'], s['normal'], s[base].clamp(0, 1)), -1)


def predict(model, x):
    # Far from the panel, quadrature error decays quickly. Limit the second
    # correction by apparent panel area to avoid tinting dark distant pixels.
    bound = .5
    if model.base == 'four':
        area = x[..., 2:3]*x[..., 3:4] / (1 + x[..., :1]**2 + x[..., 1:2]**2)
        bound = .125 * area.clamp(0, 1).square()
    return (x[..., -1:] + bound*model(x).tanh()).clamp(0, 1)


def train(base):
    torch.manual_seed(SEED)
    torch.set_num_threads(4)
    samples = [load(seed, i) for seed in TRAIN for i in range(2)]
    x = torch.cat([features(s, base)[::2, ::2].reshape(-1, 8) for s in samples])
    y = torch.cat([s['reference'][::2, ::2].reshape(-1, 1) for s in samples])
    model = nn.Sequential(nn.Linear(8, 24), nn.SiLU(), nn.Linear(24, 16),
                          nn.SiLU(), nn.Linear(16, 1))
    model.base = base
    opt = torch.optim.AdamW(model.parameters(), lr=.005)
    for step in range(2200):
        idx = torch.randint(len(x), (1024,))
        err = predict(model, x[idx]) - y[idx]
        loss = err.abs().mean() + err.square().mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
        if step in (1500, 2000):
            opt.param_groups[0]['lr'] *= .25
    torch.save(model.state_dict(), OUT / f'lighting-{base}.pt')
    return model.eval()


def expand(t):
    return F.interpolate(t.permute(2, 0, 1)[None], scale_factor=2,
                         mode="bilinear", align_corners=False)[0].permute(1, 2, 0)


def compose(s, light):
    added = s["albedo"] * light * s["panel"]
    return torch.where(s["eligible"][..., None].bool(), s["hdr"] + added, s["hdr"])


@torch.no_grad()
def evaluate(models, seeds):
    metrics = {}
    for seed in seeds:
        last = {}
        for i in range(7):
            s = load(seed, i)
            valid = s["eligible"].bool()
            target = compose(s, s["reference"])
            raw = features(s)[::2, ::2]
            lights = {"center": raw[..., -1:], "four": s["four"][::2, ::2],
                      "learned": predict(models["coarse"], raw),
                      "corrected": predict(models["four"], features(s, "four")[::2, ::2]),
                      "nine": s["nine"][::2, ::2]}
            if seed == seeds[0] and i == 0:
                # Diagnostic strip of original synthetic renders in linear order.
                from PIL import Image
                panel = [s["hdr"]] + [compose(s, expand(t)) for t in lights.values()] + [target]
                pixels = torch.cat(panel, dim=1)
                display = (pixels / (1 + pixels)).pow(1/2.2)
                Image.fromarray((255*display).round().byte().numpy()).save(OUT / f'review-{seed}.png')
            for method, light in lights.items():
                out = compose(s, expand(light))
                assert torch.equal(out[~valid], s["hdr"][~valid])
                assert torch.isfinite(out).all()
                error = out - target
                group = metrics.setdefault(method, dict(mae=[], temporal=[], cuts=[]))
                score = error[valid].abs().mean().item()
                group["mae"].append(score)
                if i == 5:
                    group["cuts"].append(score)
                if i in [2, 3, 4, 6]:
                    # One-pixel pan, excluding new pixels and the discontinuous cut.
                    shift = int(s["motion"][0, 0, 0])
                    assert shift == 1
                    mask = valid[:, :-shift] & prior[:, shift:]
                    delta = error[:, :-shift] - last[method][:, shift:]
                    group["temporal"].append(delta[mask].abs().mean().item())
                last[method] = error
            prior = valid
    return {k: {m: float(np.mean(v)) for m, v in group.items()}
            for k, group in metrics.items()}


def sample(geom, n, u, v):
    x = geom[..., 0:1] + geom[..., 2:3]*u
    y = geom[..., 1:2] + geom[..., 3:4]*v
    c = (n[..., 0:1]*x + n[..., 1:2]*y + n[..., 2:3]).relu()
    return c * (4/math.pi) * geom[..., 2:3]*geom[..., 3:4] / (1+x*x+y*y).square()


def stages(s, model, method):
    geom, n = s['geom'][::2, ::2], s['normal'][::2, ::2]
    if method == 'nine':
        q = math.sqrt(3/5)
        nodes = [(-q, 5), (0., 8), (q, 5)]
        light = sum(sample(geom, n, u, v)*(a*b/324) for u,a in nodes for v,b in nodes)
    elif method in ('four', 'corrected'):
        q = 1 / math.sqrt(3)
        light = sum(sample(geom, n, u, v) for u in (-q, q) for v in (-q, q)) * .25
    else:
        light = sample(geom, n, 0., 0.).clamp(0, 1)
    if method in ('learned', 'corrected'):
        light = predict(model, torch.cat([geom, n, light.clamp(0, 1)], -1))
    return compose(s, expand(light))


@torch.no_grad()
def benchmark(models):
    if not torch.backends.mps.is_available():
        raise RuntimeError("Apple GPU required for timing")
    mps = torch.mps
    stats = {}
    # Check the timed implementation against the offline float32 scorer.
    small = load(TEST[0], 2)
    methods = {'center': None, 'four': None, 'learned': models['coarse'],
               'corrected': models['four'], 'nine': None}
    ref = {name: stages(small, model, name) for name, model in methods.items()}
    import copy
    original = {k: copy.deepcopy(net) for k, net in models.items()}
    for net in models.values():
        net.to(device="mps", dtype=torch.float16)

    def upload(data):
        return {k: data[k].contiguous().to(device='mps', dtype=torch.float16) for k in
                ('geom', 'normal', 'albedo', 'panel', 'hdr', 'eligible')}
    for name, oracle in ref.items():
        actual = stages(upload(small), methods[name], name).float().cpu()
        torch.testing.assert_close(actual, oracle, atol=.004, rtol=.004)
    # Reuse GPU-resident inputs. The timed path contains no host readbacks.
    views = []
    for offset in (0, 1, -13):
        s = scene(TEST[0], offset, 0, 1080, 1920)
        views.append(upload({k: torch.from_numpy(v) for k, v in s.items()}))
    for name, fp16 in methods.items():
        mps.synchronize()
        start = time.perf_counter()
        out = stages(views[0], fp16, name)
        mps.synchronize()
        first = (time.perf_counter()-start)*1000
        for i in range(10):
            out = stages(views[i % 3], fp16, name)
        mps.synchronize()
        times = []
        for i in range(60):
            begin, end = mps.Event(enable_timing=True), mps.Event(enable_timing=True)
            begin.record()
            out = stages(views[i % 3], fp16, name)
            end.record()
            end.synchronize()
            times.append(begin.elapsed_time(end))
        assert min(times) > 0 and torch.isfinite(out).all().item()
        stats[name] = dict(first_1080_wall_ms=first, gpu_p50_ms=float(np.median(times)),
                           gpu_p95_ms=float(np.percentile(times, 95)),
                           driver_mib=mps.driver_allocated_memory()/2**20)
    # Time the same lighting computation in two Metal dispatches. Do not
    # include compilation, weight uploads or diagnostic readback in steady state.
    weights = {}
    for name, net in methods.items():
        net = original[net.base] if net is not None else original["coarse"]
        flat = torch.cat([p.reshape(-1) for p in net.parameters()])
        assert flat.numel() == 633
        weights[name] = flat.float().to('mps')
    compile_start = time.perf_counter()
    shader = mps.compile_shader(Path(__file__).with_name('panel.metal').read_text())
    stats['compile_wall_ms'] = (time.perf_counter()-compile_start)*1000

    def buffers(s):
        h, w = s['eligible'].shape
        return (torch.empty((h//2, w//2), device="mps", dtype=torch.float16),
                torch.empty_like(s["hdr"]))

    def run(s, pair, name, mode):
        light, rgb = pair
        h, w = s["eligible"].shape
        shader.panel_light(light, s["geom"], s["normal"], weights[name],
                           w//2, mode, threads=light.numel())
        shader.apply_light(rgb, light, s["hdr"], s["albedo"], s["eligible"],
                           s["panel"], w, h, threads=w*h)
        return rgb

    test = upload(small)
    tiny = buffers(test)
    pair = buffers(views[0])
    for mode, name in enumerate(methods):
        out = run(test, tiny, name, mode)
        torch.testing.assert_close(out.float().cpu(), ref[name], atol=.004, rtol=.004)
        valid = test['eligible'].cpu().bool()
        assert torch.equal(out.cpu()[~valid], test['hdr'].cpu()[~valid])
        mps.synchronize()
        start = time.perf_counter()
        run(views[0], pair, name, mode)
        mps.synchronize()
        first = (time.perf_counter()-start)*1000
        for i in range(10):
            run(views[i % 3], pair, name, mode)
        mps.synchronize()
        times = []
        for i in range(60):
            begin, end = mps.Event(enable_timing=True), mps.Event(enable_timing=True)
            begin.record()
            run(views[i % 3], pair, name, mode)
            end.record()
            end.synchronize()
            times.append(begin.elapsed_time(end))
        assert min(times) > 0
        stats['metal_'+name] = dict(first_1080_wall_ms=first,
            gpu_p50_ms=float(np.median(times)), gpu_p95_ms=float(np.percentile(times,95)),
            driver_mib=mps.driver_allocated_memory()/2**20)
    # Read back only after timing. Compare the actual quantized product to
    # the unquantized reference, including the error floor of stored HDR.
    for group, seeds in (("test", TEST), ("confirmation", CONFIRM)):
        errors = {name: [] for name in methods}
        temporal = {name: [] for name in methods}
        for seed in seeds:
            prior_error = {}
            for i in range(7):
                s = load(seed, i)
                valid = s["eligible"].bool()
                target = compose(s, s["reference"])
                gpu = upload(s)
                for mode, name in enumerate(methods):
                    rgb = run(gpu, tiny, name, mode).cpu()
                    assert torch.equal(rgb[~valid], s["hdr"].half()[~valid])
                    error = rgb.float() - target
                    assert torch.isfinite(error).all()
                    errors[name].append(error[valid].abs().mean().item())
                    if i == 1:
                        assert torch.equal(error, prior_error[name])
                    if i in (2, 3, 4, 6):
                        mask = valid[:, :-1] & prior_valid[:, 1:]
                        delta = error[:, :-1] - prior_error[name][:, 1:]
                        temporal[name].append(delta[mask].abs().mean().item())
                    prior_error[name] = error
                prior_valid = valid
        for name in methods:
            stats["metal_"+name][group+"_mae"] = float(np.mean(errors[name]))
            stats["metal_"+name][group+"_temporal"] = float(np.mean(temporal[name]))
    return stats

if __name__ == "__main__":
    start_time = time.perf_counter()
    generate()
    train_start = time.perf_counter()
    models = {base: train(base) for base in ('coarse', 'four')}
    result = dict(seed=SEED, generation_s=train_start-start_time,
                  training_s=time.perf_counter()-train_start, parameters=sum(p.numel() for p in models['four'].parameters()),
                  held_out=evaluate(models, TEST), confirmation=evaluate(models, CONFIRM))
    print(json.dumps(result, indent=2), flush=True)
    result["mps"] = benchmark(models)
    (OUT / "results.json").write_text(json.dumps(result, indent=2))
    print(json.dumps(result["mps"], indent=2))
