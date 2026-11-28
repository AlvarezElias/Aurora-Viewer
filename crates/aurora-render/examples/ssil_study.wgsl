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
struct Surface {
    normal: vec3<f32>,
    base: vec3<f32>,
    distance: f32,
    roughness: f32,
    metallic: f32,
    emission: vec3<f32>,
    id: f32,
};
fn surface(frag: vec4<f32>) -> Surface {
    let uv = frag.xy / camera.projection.zw;
    let ndc = vec2<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let ray = camera.forward.xyz + camera.right.xyz * ndc.x / camera.projection.x
        + camera.up.xyz * ndc.y / camera.projection.y;
    let lower = array<vec3<f32>, 7>(vec3<f32>(-1.5, -1.5, -0.1), vec3<f32>(-1.5, 1.5, 0.0),
        vec3<f32>(1.5, -1.5, 0.0), vec3<f32>(0.55, 0.55, 0.0),
        vec3<f32>(-1.1, -0.3, 0.0), vec3<f32>(-0.3, -1.0, 0.0), vec3<f32>(0.5, -0.8, 0.0));
    let upper = array<vec3<f32>, 7>(vec3<f32>(1.5, 1.5, 0.0), vec3<f32>(1.5, 1.6, 2.0),
        vec3<f32>(1.6, 1.5, 2.0), vec3<f32>(1.25, 1.25, 0.7),
        vec3<f32>(-0.6, 0.2, 0.5), vec3<f32>(0.2, -0.5, 0.35), vec3<f32>(0.9, -0.4, 0.4));
    let colours = array<vec3<f32>, 7>(vec3<f32>(0.9), vec3<f32>(0.9, 0.1, 0.08),
        vec3<f32>(0.1, 0.8, 0.15), vec3<f32>(0.9),
        vec3<f32>(0.85, 0.55, 0.15), vec3<f32>(0.3, 0.55, 0.8), vec3<f32>(0.0));
    var best = vec4<f32>(0.0, 0.0, 0.0, 1e10);
    var base = vec3<f32>(0.0);
    var index = 0u;
    let count = select(4u, 7u, camera.origin.w > 0.5);
    for (var i = 0u; i < count; i++) {
        let hit = box_hit(camera.origin.xyz, ray, lower[i], upper[i]);
        if (hit.w < best.w) { best = hit; base = colours[i]; index = i; }
    }
    var out: Surface;
    out.normal = best.xyz;
    out.base = base;
    out.distance = best.w;
    out.roughness = 0.8;
    out.metallic = select(0.0, 1.0, index == 4u);
    out.emission = select(vec3<f32>(0.0), vec3<f32>(2.0, 0.6, 0.1), index == 6u);
    out.id = f32(index + 1u);
    if (index == 4u) { out.roughness = 0.2; }
    if (index == 5u) {
        let position = camera.origin.xyz + ray * best.w;
        let tangent = normalize(cross(best.xyz, select(vec3<f32>(0.0, 0.0, 1.0), vec3<f32>(0.0, 1.0, 0.0), abs(best.z) > 0.9)));
        out.normal = normalize(best.xyz + tangent * (0.3 * sin(position.x * 35.0 + position.y * 23.0)));
        out.roughness = 0.35 + 0.5 * step(0.0, sin(position.x * 30.0) * sin(position.y * 30.0));
    }
    return out;
}
fn diffuse(s: Surface) -> vec3<f32> { return s.base * (1.0 - s.metallic); }
fn specular(s: Surface, frag: vec4<f32>) -> vec3<f32> {
    let uv = frag.xy / camera.projection.zw;
    let ndc = vec2<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let ray = camera.forward.xyz + camera.right.xyz * ndc.x / camera.projection.x + camera.up.xyz * ndc.y / camera.projection.y;
    let f0 = mix(vec3<f32>(0.04), s.base, s.metallic);
    // Schlick Fresnel is an explicit noise-free synthetic material approximation.
    return f0 + (vec3<f32>(1.0) - f0) * pow(1.0 - max(dot(s.normal, -normalize(ray)), 0.0), 5.0);
}
@fragment
fn fixture_fragment(@builtin(position) frag: vec4<f32>) -> FixtureOut {
    let s = surface(frag);
    var result: FixtureOut;
    result.normal = vec4<f32>(0.0);
    result.radiance = vec4<f32>(0.0);
    result.depth = 0.0;
    if (s.distance < 1e9) {
        let direct = 0.35 + 0.65 * max(dot(s.normal, normalize(vec3<f32>(-0.4, -0.6, 1.0))), 0.0);
        result.normal = vec4<f32>(encode_normal(s.normal), 0.0, 0.0);
        result.radiance = vec4<f32>(s.base * direct, 1.0);
        if (camera.origin.w > 0.5) {
            result.radiance = vec4<f32>(diffuse(s) * direct + specular(s, frag) * (0.15 * (1.0 - 0.5 * s.roughness)) + s.emission, 1.0);
        }
        result.depth = 0.1 / s.distance;
    }
    return result;
}
struct Guides {
    @location(0) normal: vec4<f32>,
    @location(1) diffuse: vec4<f32>,
    @location(2) specular: vec4<f32>,
    @location(3) depth_motion: vec4<f32>,
};
@fragment
fn guides_fragment(@builtin(position) frag: vec4<f32>) -> Guides {
    let s = surface(frag);
    var out: Guides;
    out.normal = vec4<f32>(0.0);
    out.diffuse = vec4<f32>(0.0);
    out.specular = vec4<f32>(0.0);
    out.depth_motion = vec4<f32>(0.0);
    if (s.distance < 1e9) {
        out.normal = vec4<f32>(s.normal, 1.0);
        out.diffuse = vec4<f32>(diffuse(s), s.roughness);
        out.specular = vec4<f32>(specular(s, frag), s.id);
        // Static, unjittered, frozen camera/object transforms: UV motion is zero.
        // Native motion is previous-current pixels, i.e. -UV * input extent.
        out.depth_motion = vec4<f32>(0.1 / s.distance, 0.0, 0.0, 1.0);
    }
    return out;
}
