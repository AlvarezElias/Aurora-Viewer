// Fork-only SSIL reconstruction. Appended to gtao.wgsl on macOS.
// Frozen 4-4-1 network trained on synthetic moving shadows by
// scripts/gfx-004/occlusion.py. Each lane evaluates one direction.
fn neural_weights(d: vec4<f32>) -> vec4<f32> {
    let mean = min(3.0, dot(d, vec4<f32>(0.25)));
    let peak = min(3.0, max(max(d.x, d.y), max(d.z, d.w)));
    let a = min(d, vec4<f32>(3.0));
    let b = a.yxwz;
    let h0 = max(vec4<f32>(0.0), a*2.785811 - b*2.008065 + (mean*1.420385 + peak*0.104096 - 0.071223));
    let h1 = max(vec4<f32>(0.0), b*2.295681 - a*3.498705 + (peak*0.462366 - mean*0.610729 + 1.169823));
    let h2 = max(vec4<f32>(0.0), b*2.929999 - a*3.204408 + (peak*0.990085 - mean*1.166233 + 0.706756));
    let h3 = max(vec4<f32>(0.0), a*3.226801 - b*2.451574 + (mean*1.864325 - peak*0.141690 - 0.045247));
    let score = h1*3.438077 + h2*3.438494 - h0*3.037597 - h3*3.070822 - 0.117392;
    return 0.2 / (1.0 + exp(clamp(-score, vec4<f32>(-20.0), vec4<f32>(20.0))));
}

// Require open links in both directions along the whole three-pixel ray.
// Never extend the official filter across a detected depth break.
fn neural_open(p: vec2<i32>, step_px: vec2<i32>, axis: u32) -> bool {
    let first = edges_at(p + step_px);
    let second = edges_at(p + 2 * step_px);
    let last = edges_at(p + 3 * step_px);
    let back = axis ^ 1u;
    return min(first[axis], first[back]) == 1.0 &&
           min(second[axis], second[back]) == 1.0 && last[back] == 1.0;
}

@compute @workgroup_size(8, 8)
fn neural_il_final(@builtin(global_invocation_id) id: vec3<u32>) {
    if (any(id.xy >= textureDimensions(il_final))) {
        return;
    }
    let p = vec2<i32>(id.xy);
    let base = denoised_il(p, true);
    // Compare the same bounce before and after filtering. Photo tiles use
    // the full image coordinate so that only one boundary crosses a photo.
    let mode = g.context.y;
    let screen_x = g.photo.x + (f32(id.x) + 0.5) * g.photo.z / f32(textureDimensions(il_final).x);
    if (mode == 0.0 || (mode == 2.0 && screen_x < 0.5)) {
        textureStore(il_final, p, base);
        return;
    }
    let x = vec2<i32>(1, 0);
    let y = vec2<i32>(0, 1);
    if (base.a < 0.999 || any(edges_at(p) < vec4<f32>(1.0)) ||
        !neural_open(p,-x,0u) || !neural_open(p,x,1u) ||
        !neural_open(p,-y,2u) || !neural_open(p,y,3u)) {
        textureStore(il_final, p, base);
        return;
    }
    let l = il_at(p-3*x);
    let r = il_at(p+3*x);
    let t = il_at(p-3*y);
    let b = il_at(p+3*y);
    if (min(min(l.a,r.a), min(t.a,b.a)) < 0.999) {
        textureStore(il_final, p, base);
        return;
    }
    // One bounded convex combination for all channels. Preserve coverage.
    let lum = vec3<f32>(0.2126, 0.7152, 0.0722);
    let c = max(0.0, dot(base.rgb, lum));
    let taps = vec4<f32>(dot(l.rgb,lum), dot(r.rgb,lum), dot(t.rgb,lum), dot(b.rgb,lum));
    let w = neural_weights(abs(taps - c) / (c + 0.02));
    let rgb = base.rgb * (1.0 - dot(w, vec4<f32>(1.0))) +
              w.x*l.rgb + w.y*r.rgb + w.z*t.rgb + w.w*b.rgb;
    textureStore(il_final, p, vec4<f32>(rgb, base.a));
}
