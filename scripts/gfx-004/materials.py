"""Fit two small studio responses on CPU. Print frozen WGSL for the fork."""
import torch
from torch import nn

torch.set_num_threads(3)
torch.manual_seed(402)


def fit(name, args, x, target):
    net = nn.Sequential(nn.Linear(len(args), 8), nn.ReLU(), nn.Linear(8, 1))
    opt = torch.optim.Adam(net.parameters(), lr=.012)
    for i in range(3600):
        if i in (2400, 3200):
            opt.param_groups[0]["lr"] *= .25
        batch = torch.randint(4096, len(x), (512,))
        error = net(x[batch]).flatten() - target[batch]
        opt.zero_grad()
        error.square().mean().backward()
        opt.step()
    with torch.no_grad():
        err = (net(x[:4096]).flatten() - target[:4096]).abs()
        if name == "studio_detail":
            # Compare the shipping default on held-out, opaque grey swatches.
            predicted = net(x[:4096]).flatten().clamp(0, .55)*.1
            d = delta[:4096]
            fade = ((slope[:4096] + d.abs() - .18)/.37).clamp(0, 1)
            gain = .85 * (1 - fade.square()*(3-2*fade))
            correction = torch.minimum(predicted, 1.25*d.abs())*gain
            correction = torch.minimum(correction, .22*(.5+c[:4096]))
            before = signal[:4096,2,2] - c[:4096]
            after = before - correction*d.sign()
            print("// texture MAE before/after", float(before.abs().mean()), float(after.abs().mean()))
        print("//", name, "held-out MAE", float(err.mean()), "p95", float(err.quantile(.95)))
    w, b, out, offset = [v.detach() for v in net.parameters()]

    def vec(t):
        return "vec4<f32>(" + ", ".join(f"{a:.7f}" for a in t) + ")"

    print("fn " + name + "(" + ", ".join(a + ": f32" for a in args) + ") -> f32 {")
    for i in range(2):
        s = slice(4*i, 4*i+4)
        print(f"    let h{i} = max(vec4<f32>(0.0),")
        for j, a in enumerate(args):
            print(f"        {a} * {vec(w[s,j])} +")
        print(f"        {vec(b[s])});")
    print(f"    return {offset[0]:.7f} + dot(h0, {vec(out[0,:4])})")
    print(f"        + dot(h1, {vec(out[0,4:])});\n}}")


# A finite source blurred by a normalized roughness kernel. Angular
# distance is in squared chord units relative to the panel radius.
d, rough = torch.rand(2, 32768)
d = d.square()*6
variance = 1 + 5*rough**4
fit("studio_lobe", ["d", "rough"], torch.stack((d, rough), 1),
    (-d/variance).exp()/variance)

# Synthetic thread patterns and edges. Recover centre luminance after
# separable 1:2:1 filtering, from the centre and four axial neighbours.
u = torch.arange(-2., 3.)
x, y = torch.meshgrid(u, u, indexing="ij")
angle, freq, phase, contrast = torch.rand(4, 32768, 1, 1)
t = (angle*6.28).cos()*x + (angle*6.28).sin()*y
signal = torch.where(freq < .25, ((t + phase*4-2)*5).tanh(),
                     (t*freq*2.6 + phase*6.28).sin()) * contrast*.45
k = torch.tensor([.25, .5, .25])
blur = nn.functional.conv2d(signal[:, None], torch.outer(k, k)[None,None])[:,0]
c = blur[:,1,1]
lr = blur[:,1,2] + blur[:,1,0]
tb = blur[:,2,1] + blur[:,0,1]
delta = c - (lr+tb)*.25
slope = (blur[:,1,2]-blur[:,1,0]).abs() + (blur[:,2,1]-blur[:,0,1]).abs()
features = torch.stack((delta.abs()*10, slope, (lr-tb).abs()), 1)
goal = ((signal[:,2,2]-c)*delta.sign()).clamp(0,.075)*10
fit("studio_detail", ["curve", "slope", "axis"], features, goal)
