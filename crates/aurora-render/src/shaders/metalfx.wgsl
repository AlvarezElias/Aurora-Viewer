// MetalFX expects previous-minus-current motion, without jitter, in input pixels.
// Object motion follows depth_normal; camera/sky reprojection follows the FSR
// input contract, without its dilation/exposure/mask representation.
struct Params { reproj: mat4x4<f32>, jitter_size: vec4<f32>, motion: vec4<f32> }
@group(0) @binding(0) var color: texture_2d<f32>;
@group(0) @binding(1) var depth: texture_depth_2d;
@group(0) @binding(2) var motion: texture_2d<f32>;
@group(0) @binding(3) var opaque: texture_2d<f32>;
@group(0) @binding(4) var<uniform> params: Params;
@group(0) @binding(5) var reconstructed: texture_2d<f32>;
@group(0) @binding(6) var linear_sampler: sampler;

@vertex
fn vertex(@builtin(vertex_index) index: u32) -> @builtin(position) vec4<f32> {
    return vec4<f32>(vec2<f32>(f32((index << 1u) & 2u), f32(index & 2u)) * 2.0 - 1.0, 0.0, 1.0);
}
struct Inputs {
    @location(0) color: vec4<f32>,
    @location(1) depth: f32,
    @location(2) motion: vec2<f32>,
    @location(3) reactive: f32,
}
@fragment
fn prepare(@builtin(position) position: vec4<f32>) -> Inputs {
    let px = vec2<i32>(position.xy);
    let size = params.jitter_size.zw;
    let current = textureLoad(color, px, 0);
    let d = textureLoad(depth, px, 0);
    let normal_motion = textureLoad(motion, px, 0);
    let object_motion = normal_motion.zw;
    let cur_uv = (position.xy - params.jitter_size.xy) / size;
    let ndc = vec2<f32>(cur_uv.x * 2.0 - 1.0, 1.0 - cur_uv.y * 2.0);
    let previous = params.reproj * vec4<f32>(ndc, max(d, 1e-7), 1.0);
    var mv = vec2<f32>(2.0);
    if previous.w > 0.0 {
        mv = vec2<f32>(previous.x / previous.w * 0.5 + 0.5, 0.5 - previous.y / previous.w * 0.5) - cur_uv;
    }
    if params.motion.x > 0.5 && d > 0.0 && any(object_motion != vec2<f32>(0.0)) { mv = -object_motion; }
    let before = textureLoad(opaque, px, 0).rgb;
    // Conservative native mask: changed blended/water/particle pixels favor
    // this frame. This is not FSR's packed/dilated mask or its exposure.
    let difference = abs(current.rgb - before);
    let reactive = max(clamp(max(difference.x, max(difference.y, difference.z)) * 4.0, 0.0, 1.0), select(0.0, 1.0, normal_motion.x > 1.5));
    let safe_rgb = select(clamp(current.rgb, vec3<f32>(0.0), vec3<f32>(65504.0)), vec3<f32>(0.0), current.rgb != current.rgb);
    return Inputs(vec4<f32>(safe_rgb, 1.0), d, mv, reactive);
}
struct Output { @location(0) color: vec4<f32>, @builtin(frag_depth) depth: f32 }
@fragment
fn resolve(@builtin(position) position: vec4<f32>) -> Output {
    let display = vec2<f32>(textureDimensions(reconstructed));
    let uv = position.xy / display;
    let size = textureDimensions(depth);
    let px = min(vec2<i32>(uv * vec2<f32>(size)), vec2<i32>(size) - 1);
    // Alpha is Aurora's current glow/cutout coverage; MetalFX must not infer it.
    let alpha = textureSampleLevel(color, linear_sampler, uv, 0.0).a;
    return Output(vec4<f32>(textureLoad(reconstructed, vec2<i32>(position.xy), 0).rgb, alpha), textureLoad(depth, px, 0));
}
