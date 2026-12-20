"""Fit a small visibility-aware key light on synthetic surface horizons.

Run from the repository root with CPU PyTorch. No image or asset input.
Print the frozen parameters for object.wgsl and independent test errors.
"""
import torch
from torch import nn
from torch.nn.functional import normalize


def fixtures(count):
    n = normalize(torch.randn(count, 3))
    n[:, 2] = n[:, 2].abs()
    # Raised angles represented by sine above the local tangent plane.
    horizon = torch.rand(count, 4).square() * torch.rand(count, 1)
    horizon[::5] = 0
    horizon[1::5, :2] = torch.rand(len(horizon[1::5]), 2)
    return torch.cat((n, horizon), 1)


def integrate(x, side):
    # Camera-space rectangle above and slightly left of the viewer.
    axis = (torch.arange(side) + .5) / side * 2 - 1
    u, v = torch.meshgrid(axis, axis, indexing="ij")
    rays = torch.stack((.72*u-.42, .62*v+.67, torch.ones_like(u)), 2).flatten(0, 1)
    radiance = rays.square().sum(1).pow(-1.5)
    radiance /= radiance.sum()
    dx, dy, _ = rays.T
    # Interpolate the four measured horizons at each sample's azimuth.
    coeff = torch.stack((-dx, dy, dx, -dy), dim=1).relu()
    coeff /= coeff.sum(1, keepdim=True).clamp_min(1e-5)
    target = []
    for batch in x.split(256):
        cosine = (batch[:, :3] @ normalize(rays).T).relu()
        visible = cosine > batch[:, 3:] @ coeff.T
        target.append((visible * cosine) @ radiance)
    return torch.cat(target)


def export(net):
    w, b, a, c = [p.detach() for p in net.parameters()]

    def vec(row):
        return "vec4<f32>(" + ", ".join(f"{v:.8f}" for v in row) + ")"

    print("fn studio_key(n: vec3<f32>, h: vec4<f32>) -> f32 {")
    for i in range(4):
        s = slice(4*i, 4*i+4)
        print(f"    let v{i} = max(vec4<f32>(0.0),")
        for j, name in enumerate(("n.x", "n.y", "n.z", "h.x", "h.y", "h.z", "h.w")):
            print(f"        {name} * {vec(w[s, j])} +")
        print(f"        {vec(b[s])});")
    print(f"    return clamp({c[0]:.8f}")
    for j, row in enumerate(a[0].reshape(4, 4)):
        print(f"        + dot(v{j}, {vec(row)})")
    print("        , 0.0, 1.0);\n}")


if __name__ == "__main__":
    torch.set_num_threads(4)
    torch.manual_seed(8251)
    x = fixtures(32768)
    y = integrate(x, 20)
    net = nn.Sequential(nn.Linear(7, 16), nn.ReLU(), nn.Linear(16, 1))
    opt = torch.optim.Adam(net.parameters(), lr=.012)
    for i in range(5500):
        if i in (3600, 4700):
            opt.param_groups[0]["lr"] *= .2
        idx = torch.randint(len(x), (768,))
        loss = (net(x[idx]).flatten()-y[idx]).square().mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
    with torch.no_grad():
        torch.manual_seed(8252)
        test = fixtures(4096)
        target = integrate(test, 48)
        err = (net(test).flatten().clamp(0, 1) - target).abs()
        clear = test.clone()
        clear[:, 3:] = 0
        baseline = (integrate(clear, 48) - target).abs()
        print("// MAE, p95, clear MAE:", err.mean().item(), err.quantile(.95).item(), baseline.mean().item())
        export(net)
