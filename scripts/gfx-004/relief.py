"""Train the studio microrelief decoder on CPU and print its WGSL weights.

A sample is a point in a local surface patch. The input is a folded patch
coordinate, a variation parameter and the material family. Supervise with
slopes from differentiable height fields and signed displacement. Neither
source assets nor captures are training inputs. Run with CPU PyTorch.
"""

import torch
from torch import nn


def patches(count, seed):
    rng = torch.Generator().manual_seed(seed)
    samples = torch.rand(count, 4, generator=rng)
    samples[:, 3].round_()
    # Include more of the small pits in training without changing the test.
    if seed == 700:
        samples[::3, :2] *= 0.38
    xy = samples[:, :2].clone().requires_grad_()
    u, v = xy.T
    variation, woven = samples[:, 2:].T
    # A shallow pit with a raised lip. The woven patch has a rounded
    # crossover, stretched along one axis, flipped at alternating crossings.
    r2 = (u.square() + v.square()) / (0.043 + 0.059 * variation)
    pit = -0.14 * (-r2).exp() + 0.042 * (-0.32 * r2).exp()
    yarn = (0.11 + 0.07 * variation) * (1 - u.square()).square() * (1 - v.square()).pow(5)
    height = torch.lerp(pit, yarn, woven)
    slopes, = torch.autograd.grad(-height.sum(), xy)
    return samples, torch.cat((slopes, 3.0 * height.detach()[:, None]), 1)


def fit():
    torch.manual_seed(699)
    x, y = patches(65536, 700)
    model = nn.Sequential(nn.Linear(4, 16), nn.ReLU(), nn.Linear(16, 3))
    opt = torch.optim.Adam(model.parameters(), lr=0.012)
    for step in range(7000):
        if step in (4500, 6200):
            opt.param_groups[0]["lr"] *= 0.2
        idx = torch.randint(len(x), (768,))
        loss = (model(x[idx]) - y[idx]).square().mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
    x, y = patches(8192, 701)
    prediction = model(x).detach()
    for i, name in enumerate(("pit", "yarn")):
        rows = x[:, 3] == i
        error = (prediction[rows] - y[rows]).abs()
        print(f"// {name} MAE {error.mean():.6f}, p95 {error.quantile(.95):.6f}, "
              f"flat MAE {y[rows].abs().mean():.6f}")
    return model


def vector(row):
    return "vec4<f32>(" + ", ".join(f"{v:.8f}" for v in row) + ")"


def export(model):
    w, b, a, c = [p.detach() for p in model.parameters()]
    print("fn studio_patch(p: vec4<f32>) -> vec3<f32> {")
    for i in range(4):
        s = slice(4*i, 4*i+4)
        print(f"    let h{i} = max(vec4<f32>(0.0),")
        for j, axis in enumerate("xyzw"):
            print(f"        p.{axis} * {vector(w[s, j])} +")
        print(f"        {vector(b[s])});")
    print("    return vec3<f32>(")
    for j in range(3):
        print(f"        {c[j]:.8f}")
        for i, row in enumerate(a[j].reshape(4, 4)):
            end = "" if i < 3 else ("," if j < 2 else ");")
            print(f"        + dot(h{i}, {vector(row)}){end}")
    print("}")


if __name__ == "__main__":
    torch.set_num_threads(3)
    export(fit())
