//! GFX-003: frozen synthetic inputs through the production SSIL estimator
//! and filter. Headless and offline; reads no assets, settings or cache.
use aurora_render::pipeline_cache::CachedPipelines;
use bytemuck::{Pod, Zeroable};
use glam::{Mat3, Mat4, Vec3, Vec4};
use std::error::Error;
use std::fs::File;
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use wgpu::util::DeviceExt;

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const WIDTH: u32 = 640;
const HEIGHT: u32 = 360;
const LIGHT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
// Mirrors the shader's GtaoParams layout, including padded mat3 columns.
#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Params {
    proj: [f32; 4],
    depth: [f32; 4],
    radius: [f32; 4],
    quality: [f32; 4],
    misc: [f32; 4],
    reproj: [[f32; 4]; 4],
    il: [f32; 4],
    temporal: [f32; 4],
    normal_view: [[f32; 4]; 3],
    own: [f32; 4],
    photo: [f32; 4],
    context: [f32; 4],
}
struct Target {
    texture: wgpu::Texture,
    view: wgpu::TextureView,
}
fn target(device: &wgpu::Device, label: &str, format: wgpu::TextureFormat, mips: u32) -> Target {
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d {
            width: WIDTH,
            height: HEIGHT,
            depth_or_array_layers: 1,
        },
        mip_level_count: mips,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::TEXTURE_BINDING
            | wgpu::TextureUsages::COPY_SRC
            | wgpu::TextureUsages::COPY_DST
            | if matches!(format, wgpu::TextureFormat::Depth32Float) {
                wgpu::TextureUsages::RENDER_ATTACHMENT
            } else {
                wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::STORAGE_BINDING
            },
        view_formats: &[],
    });
    let view = texture.create_view(&Default::default());
    Target { texture, view }
}
fn pipeline(device: &wgpu::Device, module: &wgpu::ShaderModule, entry: &str) -> wgpu::ComputePipeline {
    let bindings: &[u32] = match entry {
        "prefilter_depth0" => &[1, 3],
        "prefilter_depth" => &[2, 3],
        "main" => &[4, 5, 6, 11, 21],
        "main_bitmask" | "study_reference" => &[4, 11, 13, 14, 21],
        "denoise_il" => &[8, 10, 14],
        "denoise_il_final" => &[8, 10, 12],
        _ => unreachable!("internal study entry point"),
    };
    let mut entries = vec![wgpu::BindGroupLayoutEntry {
        binding: 0,
        visibility: wgpu::ShaderStages::COMPUTE,
        ty: wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Uniform,
            has_dynamic_offset: false,
            min_binding_size: None,
        },
        count: None,
    }];
    for &binding in bindings {
        let ty = match binding {
            3 | 5 | 6 | 12 | 14 => wgpu::BindingType::StorageTexture {
                access: wgpu::StorageTextureAccess::WriteOnly,
                format: match binding {
                    3 => wgpu::TextureFormat::R32Float,
                    6 => wgpu::TextureFormat::Rgba8Unorm,
                    _ => LIGHT,
                },
                view_dimension: wgpu::TextureViewDimension::D2,
            },
            _ => wgpu::BindingType::Texture {
                sample_type: if binding == 1 {
                    wgpu::TextureSampleType::Depth
                } else {
                    wgpu::TextureSampleType::Float { filterable: false }
                },
                view_dimension: wgpu::TextureViewDimension::D2,
                multisampled: false,
            },
        };
        entries.push(wgpu::BindGroupLayoutEntry {
            binding,
            visibility: wgpu::ShaderStages::COMPUTE,
            ty,
            count: None,
        });
    }
    let bindings = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
        label: Some(entry),
        entries: &entries,
    });
    let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        label: Some(entry),
        bind_group_layouts: &[Some(&bindings)],
        immediate_size: 0,
    });
    device.create_compute_pipeline_cached(&wgpu::ComputePipelineDescriptor {
        label: Some(entry),
        layout: Some(&layout),
        module,
        entry_point: Some(entry),
        compilation_options: Default::default(),
        cache: None,
    })
}
fn group(
    device: &wgpu::Device,
    pipe: &wgpu::ComputePipeline,
    uniform: &wgpu::Buffer,
    textures: &[(u32, &wgpu::TextureView)],
) -> wgpu::BindGroup {
    let mut entries = vec![wgpu::BindGroupEntry {
        binding: 0,
        resource: uniform.as_entire_binding(),
    }];
    entries.extend(textures.iter().map(|(binding, view)| wgpu::BindGroupEntry {
        binding: *binding,
        resource: wgpu::BindingResource::TextureView(view),
    }));
    device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("SSIL study inputs"),
        layout: &pipe.get_bind_group_layout(0),
        entries: &entries,
    })
}
fn dispatch(encoder: &mut wgpu::CommandEncoder, pipe: &wgpu::ComputePipeline, group: &wgpu::BindGroup, width: u32, height: u32) {
    let mut pass = encoder.begin_compute_pass(&Default::default());
    pass.set_pipeline(pipe);
    pass.set_bind_group(0, group, &[]);
    pass.dispatch_workgroups(width.div_ceil(8), height.div_ceil(8), 1);
}
fn copy(encoder: &mut wgpu::CommandEncoder, from: &Target, to: &Target) {
    encoder.copy_texture_to_texture(from.texture.as_image_copy(), to.texture.as_image_copy(), from.texture.size());
}
fn read(device: &wgpu::Device, queue: &wgpu::Queue, target: &Target) -> Result<Vec<[f32; 4]>> {
    let is_depth = target.texture.format() == wgpu::TextureFormat::Depth32Float;
    let pixel_bytes = if is_depth { 4 } else { 8 };
    let row = (WIDTH * pixel_bytes).div_ceil(256) * 256;
    let buffer = device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("SSIL study readback"),
        size: (u64::from(row) * u64::from(HEIGHT)).div_ceil(8) * 8,
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.copy_texture_to_buffer(
        wgpu::TexelCopyTextureInfo {
            aspect: if is_depth {
                wgpu::TextureAspect::DepthOnly
            } else {
                wgpu::TextureAspect::All
            },
            ..target.texture.as_image_copy()
        },
        wgpu::TexelCopyBufferInfo {
            buffer: &buffer,
            layout: wgpu::TexelCopyBufferLayout {
                offset: 0,
                bytes_per_row: Some(row),
                rows_per_image: None,
            },
        },
        target.texture.size(),
    );
    queue.submit([encoder.finish()]);
    let (sender, receiver) = std::sync::mpsc::channel();
    buffer.map_async(wgpu::MapMode::Read, .., move |result| {
        let _ = sender.send(result);
    });
    // An offline experiment may wait/read back; never used in the viewer frame path.
    device.poll(wgpu::PollType::wait_indefinitely())?;
    receiver.recv()??;
    let bytes = buffer.get_mapped_range(..)?;
    let mut result = Vec::with_capacity((WIDTH * HEIGHT) as usize);
    for y in 0..HEIGHT as usize {
        for x in 0..WIDTH as usize {
            let start = y * row as usize + x * pixel_bytes as usize;
            if is_depth {
                result.push([f32::from_le_bytes(bytes[start..start + 4].try_into()?), 0.0, 0.0, 1.0]);
            } else {
                result.push(std::array::from_fn(|c| {
                    half(u16::from_le_bytes([bytes[start + c * 2], bytes[start + c * 2 + 1]]))
                }));
            }
        }
    }
    if result.iter().flatten().any(|v| !v.is_finite()) {
        return Err("Non-finite GPU output".into());
    }
    Ok(result)
}
fn half(bits: u16) -> f32 {
    let sign = if bits & 0x8000 == 0 { 1.0 } else { -1.0 };
    let exponent = (bits >> 10) & 31;
    let fraction = f32::from(bits & 1023);
    sign * match exponent {
        0 => fraction * 2.0_f32.powi(-24),
        31 => {
            if fraction == 0.0 {
                f32::INFINITY
            } else {
                f32::NAN
            }
        }
        e => (1.0 + fraction / 1024.0) * 2.0_f32.powi(i32::from(e) - 15),
    }
}
fn save(directory: &Path, name: &str, pixels: &[[f32; 4]]) -> Result<()> {
    let mut pfm = BufWriter::new(File::create(directory.join(format!("{name}.pfm")))?);
    write!(pfm, "PF\n{WIDTH} {HEIGHT}\n-1.0\n")?;
    for row in pixels.as_chunks::<{ WIDTH as usize }>().0.iter().rev() {
        for pixel in row {
            for v in &pixel[..3] {
                pfm.write_all(&v.to_le_bytes())?;
            }
        }
    }
    pfm.flush()?;
    let mut ppm = BufWriter::new(File::create(directory.join(format!("{name}.ppm")))?);
    write!(ppm, "P6\n{WIDTH} {HEIGHT}\n255\n")?;
    for pixel in pixels {
        for v in &pixel[..3] {
            // Same display transform in every image; HDR data remains in PFM.
            let linear = (v * 4.0).clamp(0.0, 1.0);
            let srgb = if linear <= 0.0031308 {
                linear * 12.92
            } else {
                1.055 * linear.powf(1.0 / 2.4) - 0.055
            };
            ppm.write_all(&[(srgb * 255.0).round() as u8])?;
        }
    }
    ppm.flush()?;
    Ok(())
}
fn rmse(a: &[[f32; 4]], b: &[[f32; 4]]) -> f64 {
    let count = b.iter().filter(|pixel| pixel[3] > 0.5).count().max(1);
    let sum: f64 = a
        .iter()
        .zip(b)
        .filter(|(_, pixel)| pixel[3] > 0.5)
        .map(|(a, b)| (0..3).map(|c| (f64::from(a[c]) - f64::from(b[c])).powi(2)).sum::<f64>())
        .sum();
    (sum / (count * 3) as f64).sqrt()
}
fn main() -> Result<()> {
    let mut arguments = std::env::args_os().skip(1);
    let directory = arguments
        .next()
        .map(PathBuf::from)
        .ok_or("usage: ssil_study <output-directory> <baseline-gtao.wgsl> (synthetic offline inputs only)")?;
    let baseline = std::fs::read_to_string(arguments.next().ok_or("baseline GTAO shader path is required")?)?;
    let material_probes = match arguments.next().as_deref().and_then(|arg| arg.to_str()) {
        None => false,
        Some("--material-probes") => true,
        _ => return Err("optional third argument must be --material-probes".into()),
    };
    if arguments.next().is_some() {
        return Err("Too many arguments".into());
    }
    std::fs::create_dir_all(&directory)?;
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
        backends: aurora_render::BACKENDS,
        ..wgpu::InstanceDescriptor::new_without_display_handle()
    });
    let adapter = pollster::block_on(instance.request_adapter(&Default::default()))?;
    let info = adapter.get_info();
    println!("adapter={} backend={:?} size={WIDTH}x{HEIGHT}", info.name, info.backend);
    let (device, queue) = pollster::block_on(adapter.request_device(&Default::default()))?;
    let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some("production GTAO and SSIL study"),
        source: wgpu::ShaderSource::Wgsl(
            format!(
                "{}\n{}",
                include_str!("../src/shaders/gtao.wgsl"),
                r#"
@compute @workgroup_size(8, 8)
fn study_reference(@builtin(global_invocation_id) id: vec3<u32>) {
    if (any(id.xy >= vec2<u32>(target_size()))) { return; }
    if (depth0(vec2<i32>(id.xy)) >= FAR * 0.5) {
        textureStore(il_out, vec2<i32>(id.xy), vec4<f32>(0.0));
        return;
    }
    let count = min(u32(g.context.y), 128u);
    var sum = vec4<f32>(0.0);
    for (var phase = 0u; phase < count; phase++) {
        // Independent R2 offsets: pixel_noise's own t repeats after 64,
        // so passing t=0..127 there would falsely report convergence.
        let offset = f32(phase) * vec2<f32>(0.754877666, 0.569840291);
        sum += indirect_light(id.xy, 9.0, 3.0, offset);
    }
    textureStore(il_out, vec2<i32>(id.xy), sum / f32(max(count, 1u)));
}
"#
            )
            .into(),
        ),
    });
    let fixture = device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some("synthetic bounce visibility"),
        source: wgpu::ShaderSource::Wgsl(include_str!("ssil_study.wgsl").into()),
    });
    let normal = target(&device, "frozen world normals", LIGHT, 1);
    let scene = target(&device, "frozen source radiance", LIGHT, 1);
    let depth = target(&device, "frozen reverse-Z depth", wgpu::TextureFormat::Depth32Float, 1);
    let depths = target(&device, "view depth mips", wgpu::TextureFormat::R32Float, 5);
    let ao = target(&device, "unchanged AO", LIGHT, 1);
    let edges = target(&device, "fixed AO edges", wgpu::TextureFormat::Rgba8Unorm, 1);
    let a = target(&device, "SSIL working a", LIGHT, 1);
    let b = target(&device, "SSIL working b", LIGHT, 1);
    let raw = target(&device, "raw snapshot", LIGHT, 1);
    let filtered = target(&device, "six-pass filter", LIGHT, 1);
    let reference64 = target(&device, "64-phase reference", LIGHT, 1);
    let reference128 = target(&device, "128-phase reference", LIGHT, 1);
    let black = target(&device, "zero radiance control", LIGHT, 1);
    let origin = Vec3::new(-3.5, -3.0, 2.4);
    let forward = (Vec3::new(0.3, 0.3, 0.5) - origin).normalize();
    let right = forward.cross(Vec3::Z).normalize();
    let up = right.cross(forward);
    let py = 1.0 / (55.0_f32.to_radians() * 0.5).tan();
    let px = py * HEIGHT as f32 / WIDTH as f32;
    let camera = [
        origin.extend(if material_probes { 1.0 } else { 0.0 }).to_array(),
        right.extend(0.0).to_array(),
        up.extend(0.0).to_array(),
        forward.extend(0.0).to_array(),
        [px, py, WIDTH as f32, HEIGHT as f32],
    ];
    let camera_buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("fixed study camera"),
        contents: bytemuck::cast_slice(&camera),
        usage: wgpu::BufferUsages::UNIFORM,
    });
    let render = device.create_render_pipeline_cached(&wgpu::RenderPipelineDescriptor {
        label: Some("bounce fixture"),
        layout: None,
        vertex: wgpu::VertexState {
            module: &fixture,
            entry_point: Some("fixture_vertex"),
            compilation_options: Default::default(),
            buffers: &[],
        },
        primitive: Default::default(),
        depth_stencil: Some(wgpu::DepthStencilState {
            format: wgpu::TextureFormat::Depth32Float,
            depth_write_enabled: Some(true),
            depth_compare: Some(wgpu::CompareFunction::Always),
            stencil: Default::default(),
            bias: Default::default(),
        }),
        multisample: Default::default(),
        fragment: Some(wgpu::FragmentState {
            module: &fixture,
            entry_point: Some("fixture_fragment"),
            compilation_options: Default::default(),
            targets: &[Some(LIGHT.into()), Some(LIGHT.into())],
        }),
        multiview_mask: None,
        cache: None,
    });
    let camera_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: None,
        layout: &render.get_bind_group_layout(0),
        entries: &[wgpu::BindGroupEntry {
            binding: 0,
            resource: camera_buffer.as_entire_binding(),
        }],
    });
    let guides: Vec<_> = ["guide-normal", "guide-diffuse-roughness", "guide-specular-id", "guide-depth-motion"]
        .into_iter()
        .map(|name| (name, target(&device, name, LIGHT, 1)))
        .collect();
    let guide_pipeline = device.create_render_pipeline_cached(&wgpu::RenderPipelineDescriptor {
        label: Some("same-visibility synthetic material guides"),
        layout: None,
        vertex: wgpu::VertexState {
            module: &fixture,
            entry_point: Some("fixture_vertex"),
            compilation_options: Default::default(),
            buffers: &[],
        },
        primitive: Default::default(),
        depth_stencil: None,
        multisample: Default::default(),
        fragment: Some(wgpu::FragmentState {
            module: &fixture,
            entry_point: Some("guides_fragment"),
            compilation_options: Default::default(),
            targets: &[Some(LIGHT.into()), Some(LIGHT.into()), Some(LIGHT.into()), Some(LIGHT.into())],
        }),
        multiview_mask: None,
        cache: None,
    });
    let guide_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: None,
        layout: &guide_pipeline.get_bind_group_layout(0),
        entries: &[wgpu::BindGroupEntry {
            binding: 0,
            resource: camera_buffer.as_entire_binding(),
        }],
    });
    let normal_view = Mat3::from_cols(right, up, forward).transpose();
    let mut params = Params {
        proj: [px, py, 0.0, 0.0],
        depth: [0.1, 0.0, WIDTH as f32, HEIGHT as f32],
        radius: [0.5 * 1.457, 0.615, 2.0, 0.0],
        quality: [2.2, 3.30, 2.0, 2.0],
        misc: [1.2, 1.0, 2.0, 1.0],
        reproj: Mat4::from_cols(
            Vec4::new(px, 0.0, 0.0, 0.0),
            Vec4::new(0.0, py, 0.0, 0.0),
            Vec4::new(0.0, 0.0, 0.0, 1.0),
            Vec4::ZERO,
        )
        .to_cols_array_2d(),
        il: [0.35, 1.5, 1.0, 0.1],
        temporal: [0.0, 1.0, 0.03, 1.25],
        normal_view: [
            normal_view.x_axis.extend(0.0).to_array(),
            normal_view.y_axis.extend(0.0).to_array(),
            normal_view.z_axis.extend(0.0).to_array(),
        ],
        own: [0.2, 0.6, 0.0, 0.0],
        photo: [0.0, 0.0, 1.0, 1.0],
        context: [0.0; 4],
    };
    let uniform = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("fixed production SSIL parameters"),
        contents: bytemuck::bytes_of(&params),
        usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
    });
    let mut encoder = device.create_command_encoder(&Default::default());
    {
        let attachment = |view| {
            Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations {
                    load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                    store: wgpu::StoreOp::Store,
                },
            })
        };
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            color_attachments: &[attachment(&normal.view), attachment(&scene.view)],
            depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                view: &depth.view,
                depth_ops: Some(wgpu::Operations {
                    load: wgpu::LoadOp::Clear(0.0),
                    store: wgpu::StoreOp::Store,
                }),
                stencil_ops: None,
            }),
            ..Default::default()
        });
        pass.set_pipeline(&render);
        pass.set_bind_group(0, &camera_group, &[]);
        pass.draw(0..3, 0..1);
    }
    {
        let attachments: Vec<_> = guides
            .iter()
            .map(|(_, target)| {
                Some(wgpu::RenderPassColorAttachment {
                    view: &target.view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                        store: wgpu::StoreOp::Store,
                    },
                })
            })
            .collect();
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            color_attachments: &attachments,
            ..Default::default()
        });
        pass.set_pipeline(&guide_pipeline);
        pass.set_bind_group(0, &guide_group, &[]);
        pass.draw(0..3, 0..1);
    }
    let mip = |level| {
        depths.texture.create_view(&wgpu::TextureViewDescriptor {
            base_mip_level: level,
            mip_level_count: Some(1),
            ..Default::default()
        })
    };
    let pre0 = pipeline(&device, &shader, "prefilter_depth0");
    dispatch(
        &mut encoder,
        &pre0,
        &group(&device, &pre0, &uniform, &[(1, &depth.view), (3, &mip(0))]),
        WIDTH,
        HEIGHT,
    );
    let pre = pipeline(&device, &shader, "prefilter_depth");
    for level in 1..5 {
        dispatch(
            &mut encoder,
            &pre,
            &group(&device, &pre, &uniform, &[(2, &mip(level - 1)), (3, &mip(level))]),
            WIDTH >> level,
            HEIGHT >> level,
        );
    }
    let main = pipeline(&device, &shader, "main");
    dispatch(
        &mut encoder,
        &main,
        &group(
            &device,
            &main,
            &uniform,
            &[
                (4, &depths.view),
                (5, &ao.view),
                (6, &edges.view),
                (11, &normal.view),
                (21, &depths.view),
            ],
        ),
        WIDTH,
        HEIGHT,
    );
    let raw_pipe = pipeline(&device, &shader, "main_bitmask");
    let light_group = |pipe: &wgpu::ComputePipeline, source: &Target, output: &Target| {
        group(
            &device,
            pipe,
            &uniform,
            &[
                (4, &depths.view),
                (11, &normal.view),
                (13, &source.view),
                (14, &output.view),
                (21, &depths.view),
            ],
        )
    };
    dispatch(&mut encoder, &raw_pipe, &light_group(&raw_pipe, &scene, &a), WIDTH, HEIGHT);
    copy(&mut encoder, &a, &raw);
    let blur = pipeline(&device, &shader, "denoise_il");
    let final_blur = pipeline(&device, &shader, "denoise_il_final");
    for i in 0..6 {
        let (source, output) = if i % 2 == 0 { (&a, &b) } else { (&b, &a) };
        if i == 5 {
            dispatch(
                &mut encoder,
                &final_blur,
                &group(
                    &device,
                    &final_blur,
                    &uniform,
                    &[(8, &edges.view), (10, &source.view), (12, &filtered.view)],
                ),
                WIDTH,
                HEIGHT,
            );
        } else {
            dispatch(
                &mut encoder,
                &blur,
                &group(
                    &device,
                    &blur,
                    &uniform,
                    &[(8, &edges.view), (10, &source.view), (14, &output.view)],
                ),
                WIDTH,
                HEIGHT,
            );
        }
    }
    queue.submit([encoder.finish()]);
    let ao_before = read(&device, &queue, &ao)?;
    let raw_pixels = read(&device, &queue, &raw)?;
    let filtered_pixels = read(&device, &queue, &filtered)?;
    let reference = pipeline(&device, &shader, "study_reference");
    for (count, output) in [(64, &reference64), (128, &reference128)] {
        params.context[1] = count as f32;
        queue.write_buffer(&uniform, 0, bytemuck::bytes_of(&params));
        let mut encoder = device.create_command_encoder(&Default::default());
        dispatch(&mut encoder, &reference, &light_group(&reference, &scene, output), WIDTH, HEIGHT);
        queue.submit([encoder.finish()]);
    }
    let ref64 = read(&device, &queue, &reference64)?;
    let ref128 = read(&device, &queue, &reference128)?;
    let mut encoder = device.create_command_encoder(&Default::default());
    dispatch(&mut encoder, &raw_pipe, &light_group(&raw_pipe, &scene, &a), WIDTH, HEIGHT);
    dispatch(&mut encoder, &raw_pipe, &light_group(&raw_pipe, &black, &b), WIDTH, HEIGHT);
    queue.submit([encoder.finish()]);
    let repeated = read(&device, &queue, &a)?;
    let zero = read(&device, &queue, &b)?;
    if raw_pixels != repeated {
        return Err("Frozen-input raw repeat differs".into());
    }
    if zero.iter().any(|p| p[..3].iter().any(|v| *v != 0.0)) {
        return Err("Zero source produced indirect light".into());
    }
    if ao_before != read(&device, &queue, &ao)? {
        return Err("SSIL variants changed AO".into());
    }
    if raw_pixels.iter().all(|p| p[..3].iter().all(|v| *v == 0.0)) {
        return Err("Fixture produced no SSIL signal".into());
    }
    let baseline_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some("GTAO before estimator extraction"),
        source: wgpu::ShaderSource::Wgsl(baseline.into()),
    });
    let baseline_pipeline = pipeline(&device, &baseline_shader, "main_bitmask");
    let mut encoder = device.create_command_encoder(&Default::default());
    dispatch(
        &mut encoder,
        &baseline_pipeline,
        &light_group(&baseline_pipeline, &scene, &a),
        WIDTH,
        HEIGHT,
    );
    queue.submit([encoder.finish()]);
    if raw_pixels != read(&device, &queue, &a)? {
        return Err("Extracted estimator differs from the baseline shader on the fixture".into());
    }
    println!("PASS: baseline shader matches extracted estimator bit for bit on the fixture.");
    for (name, pixels) in [
        ("source", read(&device, &queue, &scene)?),
        ("raw", raw_pixels.clone()),
        ("filtered", filtered_pixels.clone()),
        ("reference64", ref64.clone()),
        ("reference128", ref128.clone()),
    ] {
        save(&directory, name, &pixels)?;
    }
    // File transfer is deliberately offline, not evidence of a live wgpu/Metal bridge.
    for (name, target) in &guides {
        let pixels = read(&device, &queue, target)?;
        save(&directory, name, &pixels)?;
        std::fs::write(directory.join(format!("{name}.rgba32f")), bytemuck::cast_slice(&pixels))?;
    }
    for (name, pixels) in [
        ("native-depth", read(&device, &queue, &depth)?),
        ("source", read(&device, &queue, &scene)?),
        ("packed-normal", read(&device, &queue, &normal)?),
        ("raw", raw_pixels.clone()),
        ("filtered", filtered_pixels.clone()),
        ("reference64", ref64.clone()),
        ("reference128", ref128.clone()),
    ] {
        std::fs::write(directory.join(format!("{name}.rgba32f")), bytemuck::cast_slice(&pixels))?;
    }
    let view = glam::camera::rh::view::look_to_mat4(origin, forward, Vec3::Z);
    let projection =
        glam::camera::rh::proj::directx::perspective_infinite_reverse(55.0_f32.to_radians(), WIDTH as f32 / HEIGHT as f32, 0.1);
    let manifest = format!(
        r#"{{"width": {WIDTH}, "height": {HEIGHT}, "material_probes": {material_probes},
        "world_to_view": {:?}, "view_to_clip": {:?}, "origin": {:?}, "jitter": [0, 0],
        "motion": "current_minus_previous_uv", "depth": "reverse_z_near_0.1"}}"#,
        view.to_cols_array(),
        projection.to_cols_array(),
        origin.to_array()
    );
    std::fs::write(directory.join("native-inputs.json"), manifest)?;
    let raw_error = rmse(&raw_pixels, &ref128);
    let filtered_error = rmse(&filtered_pixels, &ref128);
    let convergence = rmse(&ref64, &ref128);
    let metrics = format!(
        "{{\n  \"width\": {WIDTH}, \"height\": {HEIGHT},\n  \"raw_rmse\": {raw_error},\n  \"filtered_rmse\": {filtered_error},\n  \"reference_64_128_rmse\": {convergence},\n  \"raw_repeat_identical\": true, \"zero_source_black\": true, \"ao_unchanged\": true\n}}\n"
    );
    std::fs::write(directory.join("metrics.json"), &metrics)?;
    println!("{metrics}");
    if convergence > raw_error * 0.1 {
        return Err("Reference not converged within 10% of raw error; do not use it as ground truth".into());
    }
    println!("PASS: frozen raw/filter/reference outputs; no neural denoiser executed.");
    Ok(())
}
