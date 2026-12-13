"""Train the optional SSIL final filter on moving, synthetic soft shadows."""
from pathlib import Path
import json

import torch
from torch import nn
from torch.nn import functional as F

OUT = Path(".scratch/occlusion")
TRAIN = range(48)
TEST = range(100, 112)
CONFIRM = range(301, 325)
torch.set_num_threads(4)


def frame(seed, t):
    # Parallel receiver and uniform rectangular source. One moving box
    # intersects the rays. Integrate its projected shadow by exact overlap.
    g = torch.Generator().manual_seed(seed)
    def rnd():
        return torch.rand((), generator=g)
    y, x = torch.meshgrid(torch.arange(56), torch.arange(80), indexing="ij")
    angle = rnd()*3
    u, v = x-40., y-28.
    a = u*angle.cos()+v*angle.sin()+rnd()*16-8+2*t
    b = v*angle.cos()-u*angle.sin()+rnd()*12-6-t
    radius = .6+rnd()**2*12
    def overlap(pos, extent):
        return ((pos+radius).clamp(-extent, extent) -
                (pos-radius).clamp(-extent, extent))/(2*radius)
    blocked = overlap(a, 3+18*rnd())*overlap(b, 4+14*rnd())
    split = 15+int(rnd()*50)
    plane = x < split
    sun = .04+rnd()**2
    ambient = .01+.18*rnd()
    base = torch.where(plane, ambient, ambient+.2*rnd())
    intensity = torch.where(plane, sun, sun*(.2+1.4*rnd()))
    target = base+intensity*(1-blocked)
    # A frozen spatial sampling pattern as in Aurora's unaccumulated SSIL.
    samples = [2, 4, 8, 16][seed % 4]
    visible = (torch.rand((samples, *x.shape), generator=g) >= blocked).float()
    raw = base+intensity*visible.mean(0)
    raw *= .35+1.3*torch.rand(x.shape, generator=g)
    return raw, target, split


def blur(x, final):
    # Full-open edges inside either plane, with Aurora's two centre weights.
    kernel = x.new_tensor([[.85, 1., .85], [1., 1.2 if final else .24, 1.], [.85, 1., .85]])
    return F.conv2d(F.pad(x[:, None], (1,)*4, mode="replicate"),
                    (kernel/kernel.sum())[None, None])[:, 0]


def data(seeds):
    batches = []
    for seed in seeds:
        raw, target, split = zip(*(frame(seed, t) for t in (0, 1, 2, 3, -5, -4)))
        x = torch.stack(raw)
        def filtered(x, final):
            return torch.cat([blur(part, final) for part in x.split([split[0], 80-split[0]], -1)], -1)
        for _ in range(5):
            x = filtered(x, False)
        baseline = filtered(x, True)
        # Avoid any extra mixing within three pixels of a depth break.
        valid = torch.ones_like(x, dtype=torch.bool)
        valid[:, :, split[0]-3:split[0]+3] = False
        padded = F.pad(x[:, None], (3,)*4, mode="replicate")[:, 0]
        h, w = x.shape[1:]
        taps = torch.stack([padded[:, y:y+h, z:z+w] for y,z in
                            ((3,0), (3,6), (0,3), (6,3))], -1)
        dif = taps-baseline[..., None]
        contrast = dif.abs() / (baseline[..., None]+.02)
        features = torch.stack([contrast, contrast.mean(-1, keepdim=True).expand_as(dif),
                                contrast[..., [1,0,3,2]], contrast.amax(-1, keepdim=True).expand_as(dif)], -1)
        batches.append((features.clamp_max(3), dif*valid[..., None], baseline, torch.stack(target)))
    return tuple(torch.stack(x) for x in zip(*batches))


def train():
    torch.manual_seed(349)
    x, delta, base, target = data(TRAIN)
    x, delta = x.reshape(-1,4,4), delta.reshape(-1,4)
    err = (base-target).flatten()
    net = nn.Sequential(nn.Linear(4, 4), nn.ReLU(), nn.Linear(4, 1))
    opt = torch.optim.Adam(net.parameters(), lr=.012)
    for i in range(1500):
        # Pair consecutive shadow positions, excluding the jump.
        start = torch.randint(len(x)//(6*56*80), (1024,))*6
        phase = torch.tensor([0,1,2,4])[torch.randint(4, (1024,))]
        idx = (start+phase)*56*80+torch.randint(56*80, (1024,))
        idx = torch.cat((idx, idx+56*80))
        weight = net(x[idx]).squeeze(-1).sigmoid()*.8
        residual = err[idx]+(weight*delta[idx]).mean(-1)
        loss = residual.square().mean()+4*(residual[:1024]-residual[1024:]).square().mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
    # Tune fixed and range weights on the same training scenes.
    def fits(weight):
        d = (weight*delta).mean(-1)
        k = (-err.dot(d)/d.dot(d)).clamp(0,.8)
        return (err+k*d).square().mean().item(), k.item()
    fixed = fits(1.)[1]
    _, amp, scale = min((*fits(torch.exp(-s*x[...,0].square())), s)
                        for s in (.25, 1., 2., 4., 8., 16., 32., 64., 128.))
    return net.eval(), fixed, amp, scale


@torch.no_grad()
def evaluate(model, seeds):
    net, fixed, amp, scale = model
    x, delta, base, target = data(seeds)
    values = {"official": base, "fixed": base+fixed*delta.mean(-1),
              "range": base+amp*(delta*torch.exp(-scale*x[...,0].square())).mean(-1),
              "neural": base+.8*(delta*net(x).squeeze(-1).sigmoid()).mean(-1)}
    results = {}
    for name, value in values.items():
        assert torch.isfinite(value).all() and value.min() >= 0
        assert torch.equal(value[delta.abs().sum(-1)==0], base[delta.abs().sum(-1)==0])
        err = value-target
        per = err.square().mean((1,2,3)).sqrt()
        temporal = err[:, [1,2,3,5]]-err[:, [0,1,2,4]]
        results[name] = dict(rmse=err.square().mean().sqrt().item(),
                             temporal=temporal.square().mean().sqrt().item(),
                             cut=err[:,4].square().mean().sqrt().item(),
                             wins=int((per < (base-target).square().mean((1,2,3)).sqrt()).sum()))
    return results


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True, parents=True)
    model = train()
    result = dict(test=evaluate(model, TEST), confirmation=evaluate(model, CONFIRM),
                  controls=model[1:], weights=[p.tolist() for p in model[0].parameters()])
    (OUT / "results.json").write_text(json.dumps(result, indent=2))
    print(result)
