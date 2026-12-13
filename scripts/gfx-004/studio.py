"""Fit a small diffuse studio light field to three rectangular area sources.

Run from the checkout root. The only inputs are synthetic unit normals.
Outputs in .scratch are for comparing the frozen coefficients in common.wgsl.
"""
from pathlib import Path
import torch
from torch import nn
from torch.nn.functional import normalize

OUT = Path(".scratch/studio")
# View space: right, up, towards the camera. Each panel's RGB is its
# contribution on a surface facing the centre before the other lights.
PANELS = [
    ((-.76, .63, .72), .66, .88, (.83, .56, .35)),
    ((.88, .16, .31), .68, .78, (.14, .27, .54)),
    ((.46, .71, -.74), .48, .28, (.32, .53, .84)),
]


def reference(n, side):
    result = torch.zeros_like(n)
    t = 2*(torch.arange(side)+.5)/side-1
    u, v = torch.meshgrid(t, t, indexing="ij")
    for axis, width, height, color in PANELS:
        z = normalize(torch.tensor(axis), dim=0)
        x = normalize(torch.linalg.cross(z, torch.tensor([0., 1., 0.])), dim=0)
        y = torch.linalg.cross(z, x)
        d = z + width*u.reshape(-1, 1)*x + height*v.reshape(-1, 1)*y
        # Lambert cosine times projected solid angle of the panel.
        w = d.square().sum(1).pow(-2)
        for start in range(0, len(n), 512):
            part = n[start:start+512]
            response = (part @ d.T).relu() @ w / w.sum()
            result[start:start+512] += response[:, None]*torch.tensor(color)
    return result


def vec(values):
    return "vec4<f32>(" + ", ".join(f"{v:.7f}" for v in values) + ")"


def export(net):
    lines = []
    w, bias, out, offset = [p.detach() for p in net.parameters()]
    for i in range(3):
        group = slice(i*4, (i+1)*4)
        lines.append(f"    let h{i} = max(vec4<f32>(0.0),")
        for j, axis in enumerate("xyz"):
            lines.append(f"        n.{axis} * {vec(w[group, j])} +")
        lines.append(f"        {vec(bias[group])});")
    for i, channel in enumerate("rgb"):
        lines.append(f"    let {channel} = {offset[i]:.7f}")
        for j, row in enumerate(out[i].reshape(3, 4)):
            lines.append(f"        + dot(h{j}, {vec(row)})" + (";" if j == 2 else ""))
    return "\n".join(lines)


def train():
    torch.set_num_threads(4)
    torch.manual_seed(933)
    normals = normalize(torch.randn(16384, 3))
    target = reference(normals, 24)
    net = nn.Sequential(nn.Linear(3, 12), nn.ReLU(), nn.Linear(12, 3))
    optimizer = torch.optim.Adam(net.parameters(), lr=.015)
    for i in range(4500):
        if i in (3000, 4000):
            optimizer.param_groups[0]['lr'] *= .2
        ids = torch.randint(len(normals), (1024,))
        err = net(normals[ids]) - target[ids]
        optimizer.zero_grad()
        err.square().mean().backward()
        optimizer.step()
    with torch.no_grad():
        torch.manual_seed(7481)
        test = normalize(torch.randn(4096, 3))
        truth = reference(test, 48)
        predicted = net(test).clamp(0, 1.25)
        assert torch.isfinite(predicted).all()
        diff = (predicted-truth).abs()
        print("Independent normal MAE, p95 and max", diff.mean().item(),
              diff.quantile(.95).item(), diff.max().item())
        print("24 vs 48 MAE", (reference(test, 24)-truth).abs().mean().item())
        print("Front, right, up", net(torch.eye(3)[[2, 0, 1]]).clamp(0, 1.25))
        assert diff.mean() < .015 and diff.max() < .1
        OUT.mkdir(exist_ok=True, parents=True)
        (OUT / "coefficients.wgsl").write_text(export(net)+"\n")


if __name__ == "__main__":
    train()
