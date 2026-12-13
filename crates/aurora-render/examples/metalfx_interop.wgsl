// Synthetic GPU producer and non-identity downstream consumer for GFX-001.
struct Parameters { width: u32, height: u32, frame: u32, pad: u32 }
@group(0) @binding(0) var<uniform> parameters: Parameters;
@group(0) @binding(1) var reconstructed: texture_2d<f32>;
@group(0) @binding(2) var<storage, read_write> result: array<vec4<f32>>;

@vertex
fn vertex(@builtin(vertex_index) index: u32) -> @builtin(position) vec4<f32> {
    let x = f32((index << 1u) & 2u);
    let y = f32(index & 2u);
    return vec4<f32>(x * 2.0 - 1.0, y * 2.0 - 1.0, 0.0, 1.0);
}
struct Produced {
    @location(0) color: vec4<f32>,
    @location(1) depth: f32,
    @location(2) motion: vec2<f32>,
}
@fragment
fn produce(@builtin(position) position: vec4<f32>) -> Produced {
    let quadrant = vec2<f32>(position.xy >= vec2<f32>(f32(parameters.width), f32(parameters.height)) * 0.5);
    var color = vec3<f32>(0.125 + quadrant.x * 0.25, 0.25 + quadrant.y * 0.25, 0.625);
    if parameters.frame == 3u {
        color = vec3<f32>(0.75 - quadrant.y * 0.25, 0.125 + quadrant.x * 0.25, 0.25);
    }
    return Produced(vec4<f32>(color, 1.0), 0.5, vec2<f32>(0.0));
}
@compute @workgroup_size(8, 8)
fn consume(@builtin(global_invocation_id) id: vec3<u32>) {
    let size = textureDimensions(reconstructed);
    if any(id.xy >= size) { return; }
    let color = textureLoad(reconstructed, id.xy, 0);
    result[id.y * size.x + id.x] = vec4<f32>(color.b, color.r * 0.5, color.g + 0.125, 1.0);
}
