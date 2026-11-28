// Synthetic primary visibility for GFX-003. Geometry follows the floor,
// red/green walls and white box of demo.rs's AURORA_DEMO_BOUNCE fixture,
// translated to a local origin. This is not Aurora's material/lighting pass.
struct Camera {
    origin: vec4<f32>,
    right: vec4<f32>,
    up: vec4<f32>,
    forward: vec4<f32>,
    projection: vec4<f32>,
};
@group(0) @binding(0) var<uniform> camera: Camera;
struct FixtureOut {
    @location(0) normal: vec4<f32>,
    @location(1) radiance: vec4<f32>,
    @builtin(frag_depth) depth: f32,
};
@vertex
fn fixture_vertex(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
    let xy = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4<f32>(xy * 2.0 - 1.0, 0.0, 1.0);
}
fn box_hit(origin: vec3<f32>, ray: vec3<f32>, lo: vec3<f32>, hi: vec3<f32>) -> vec4<f32> {
    let a = (lo - origin) / ray;
    let b = (hi - origin) / ray;
    let near = min(a, b);
    let far = max(a, b);
    let t = max(max(near.x, near.y), near.z);
    if (t <= 0.0 || t > min(min(far.x, far.y), far.z)) {
        return vec4<f32>(0.0, 0.0, 0.0, 1e10);
    }
    var n = vec3<f32>(0.0);
    if (near.x >= max(near.y, near.z)) { n.x = -sign(ray.x); }
    else if (near.y >= near.z) { n.y = -sign(ray.y); }
    else { n.z = -sign(ray.z); }
    return vec4<f32>(n, t);
}
fn encode_normal(n: vec3<f32>) -> vec2<f32> {
    let p = n / (abs(n.x) + abs(n.y) + abs(n.z));
    var xy = p.xy;
    if (p.z < 0.0) {
        xy = (vec2<f32>(1.0) - abs(p.yx)) * select(vec2<f32>(-1.0), vec2<f32>(1.0), p.xy >= vec2<f32>(0.0));
    }
    return xy * 0.5 + 0.5;
}
@fragment
fn fixture_fragment(@builtin(position) frag: vec4<f32>) -> FixtureOut {
    let uv = frag.xy / camera.projection.zw;
    let ndc = vec2<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let ray = camera.forward.xyz + camera.right.xyz * ndc.x / camera.projection.x
        + camera.up.xyz * ndc.y / camera.projection.y;
    let lower = array<vec3<f32>, 4>(vec3<f32>(-1.5, -1.5, -0.1), vec3<f32>(-1.5, 1.5, 0.0),
        vec3<f32>(1.5, -1.5, 0.0), vec3<f32>(0.55, 0.55, 0.0));
    let upper = array<vec3<f32>, 4>(vec3<f32>(1.5, 1.5, 0.0), vec3<f32>(1.5, 1.6, 2.0),
        vec3<f32>(1.6, 1.5, 2.0), vec3<f32>(1.25, 1.25, 0.7));
    let colours = array<vec3<f32>, 4>(vec3<f32>(0.9), vec3<f32>(0.9, 0.1, 0.08),
        vec3<f32>(0.1, 0.8, 0.15), vec3<f32>(0.9));
    var best = vec4<f32>(0.0, 0.0, 0.0, 1e10);
    var base = vec3<f32>(0.0);
    for (var i = 0u; i < 4u; i++) {
        let hit = box_hit(camera.origin.xyz, ray, lower[i], upper[i]);
        if (hit.w < best.w) { best = hit; base = colours[i]; }
    }
    var result: FixtureOut;
    result.normal = vec4<f32>(0.0);
    result.radiance = vec4<f32>(0.0);
    result.depth = 0.0;
    if (best.w < 1e9) {
        // Fixed, noise-free illumination. No feedback from any SSIL output.
        let direct = 0.35 + 0.65 * max(dot(best.xyz, normalize(vec3<f32>(-0.4, -0.6, 1.0))), 0.0);
        result.normal = vec4<f32>(encode_normal(best.xyz), 0.0, 0.0);
        result.radiance = vec4<f32>(base * direct, 1.0);
        result.depth = 0.1 / best.w;
    }
    return result;
}
