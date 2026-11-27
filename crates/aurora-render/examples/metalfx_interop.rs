//! GFX-001: bounded wgpu -> MetalFX -> wgpu experiment, never a viewer mode.
//! Requires macOS 13+ (MetalFX framework). No grid, assets or shared settings.
//! Native API: Apple's MTLFXTemporalScaler.h; wgpu contract: pinned HAL sources.
//! Run with Metal API validation; see docs/TESTING.md for refusal/negative controls.
#[cfg(not(target_os = "macos"))]
fn main() -> std::process::ExitCode {
    eprintln!("metalfx_interop: requires macOS 13+ and a supported Metal device");
    std::process::ExitCode::from(2)
}

#[cfg(target_os = "macos")]
fn main() -> std::process::ExitCode {
    use std::process::ExitCode;
    match std::env::args().skip(1).collect::<Vec<_>>().as_slice() {
        [mode] if mode == "simulate-unsupported" => {
            eprintln!("metalfx_interop: simulated_unsupported_device (no GPU allocation)");
            ExitCode::from(2)
        }
        args if args.is_empty() || args == ["smoke"] || args == ["skip-native"] => match native::run(args == ["skip-native"]) {
            Ok(true) => ExitCode::SUCCESS,
            Ok(false) => ExitCode::from(2),
            Err(error) => {
                eprintln!("metalfx_interop: {error}");
                ExitCode::FAILURE
            }
        },
        _ => {
            eprintln!("usage: metalfx_interop [smoke|simulate-unsupported|skip-native]");
            ExitCode::FAILURE
        }
    }
}

#[cfg(target_os = "macos")]
mod native {
    use objc2::{
        Message, msg_send,
        rc::{Retained, autoreleasepool},
        runtime::{AnyClass, AnyObject, ProtocolObject},
    };
    use objc2_metal::{MTLDevice, MTLHazardTrackingMode, MTLPixelFormat, MTLResource, MTLStorageMode, MTLTexture, MTLTextureUsage};
    use std::{error::Error, sync::mpsc, time::Duration};
    use wgpu::{hal, util::DeviceExt};
    type Result<T> = std::result::Result<T, Box<dyn Error>>;
    const FRAMES: u32 = 4;
    const LABEL: &str = "Test gfx-001-metalfx interop [AUTOMATION - DO NOT TOUCH]";

    // SAFETY: Empty block links the system framework only in this opt-in macOS
    // executable; it declares no unchecked C functions. The viewer is unaffected.
    #[link(name = "MetalFX", kind = "framework")]
    unsafe extern "C" {}

    pub fn run(skip_native: bool) -> Result<bool> {
        autoreleasepool(|_| {
            let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
            desc.backends = wgpu::Backends::METAL;
            desc.flags = wgpu::InstanceFlags::debugging();
            let instance = wgpu::Instance::new(desc);
            let adapter = pollster::block_on(instance.request_adapter(&Default::default()))?;
            println!(
                "adapter={:?}; wgpu backend={:?}",
                adapter.get_info().name,
                adapter.get_info().backend
            );
            // SAFETY: Read-only borrow of the selected adapter's exact Metal device.
            let raw = unsafe { adapter.as_hal::<hal::api::Metal>() }.ok_or("not_a_metal_adapter")?;
            let metal = raw.raw_device().retain();
            drop(raw);
            let Some(class) = AnyClass::get(c"MTLFXTemporalScalerDescriptor") else {
                eprintln!("metalfx_interop: metalfx_class_unavailable");
                return Ok(false);
            };
            // SAFETY: Class method and BOOL return match MTLFXTemporalScaler.h (macOS 13+).
            let supported: bool = unsafe { msg_send![class, supportsDevice: &*metal] };
            if !supported {
                eprintln!("metalfx_interop: unsupported_metal_device");
                return Ok(false);
            }
            let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
                label: Some(LABEL),
                ..Default::default()
            }))?;
            // Recreate scaler/targets at a second size; no assumption that histories survive resize.
            for (width, height) in [(320, 180), (192, 128)] {
                smoke(&device, &queue, &metal, class, width, height, skip_native)?;
            }
            println!("outcome=wgpu_metalfx_roundtrip_passed; frames=8; reset_frames=0,3 per size; no_viewer_change=true");
            Ok(true)
        })
    }

    fn scaler(class: &AnyClass, metal: &ProtocolObject<dyn MTLDevice>, width: u32, height: u32) -> Result<Retained<AnyObject>> {
        // SAFETY: Descriptor selectors/types follow MTLFXTemporalScaler.h. Owned `new`
        // results are retained by objc2. Formats and sizes match the textures below.
        unsafe {
            let descriptor: Retained<AnyObject> = msg_send![class, new];
            let _: () = msg_send![&*descriptor, setInputWidth: width as usize];
            let _: () = msg_send![&*descriptor, setInputHeight: height as usize];
            let _: () = msg_send![&*descriptor, setOutputWidth: (width * 2) as usize];
            let _: () = msg_send![&*descriptor, setOutputHeight: (height * 2) as usize];
            let _: () = msg_send![&*descriptor, setColorTextureFormat: MTLPixelFormat::RGBA16Float];
            let _: () = msg_send![&*descriptor, setDepthTextureFormat: MTLPixelFormat::R32Float];
            let _: () = msg_send![&*descriptor, setMotionTextureFormat: MTLPixelFormat::RG16Float];
            let _: () = msg_send![&*descriptor, setOutputTextureFormat: MTLPixelFormat::RGBA16Float];
            let _: () = msg_send![&*descriptor, setAutoExposureEnabled: false];
            let scaler: Option<Retained<AnyObject>> = msg_send![&*descriptor, newTemporalScalerWithDevice: metal];
            scaler.ok_or_else(|| "scaler_creation_refused".into())
        }
    }

    fn texture(device: &wgpu::Device, width: u32, height: u32, format: wgpu::TextureFormat, output: bool) -> wgpu::Texture {
        device.create_texture(&wgpu::TextureDescriptor {
            label: Some(LABEL),
            size: wgpu::Extent3d {
                width,
                height,
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                | wgpu::TextureUsages::TEXTURE_BINDING
                | if output {
                    wgpu::TextureUsages::STORAGE_BINDING
                } else {
                    wgpu::TextureUsages::empty()
                },
            view_formats: &[],
        })
    }

    fn native_texture(texture: &wgpu::Texture) -> Result<Retained<ProtocolObject<dyn MTLTexture>>> {
        // SAFETY: Retain a live texture without destroying/mutating wgpu's handle.
        let raw = unsafe { texture.as_hal::<hal::api::Metal>() }.ok_or("not_a_metal_texture")?;
        Ok(raw.raw_handle().retain())
    }

    fn smoke(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        metal: &ProtocolObject<dyn MTLDevice>,
        class: &AnyClass,
        width: u32,
        height: u32,
        skip_native: bool,
    ) -> Result<()> {
        let scaler = scaler(class, metal, width, height)?;
        let color = texture(device, width, height, wgpu::TextureFormat::Rgba16Float, false);
        let depth = texture(device, width, height, wgpu::TextureFormat::R32Float, false);
        let motion = texture(device, width, height, wgpu::TextureFormat::Rg16Float, false);
        let exposure = texture(device, 1, 1, wgpu::TextureFormat::R16Float, false);
        let output = texture(device, width * 2, height * 2, wgpu::TextureFormat::Rgba16Float, true);
        let textures = [&color, &depth, &motion, &exposure, &output];
        let natives = textures.map(native_texture).into_iter().collect::<Result<Vec<_>>>()?;
        // SAFETY: Getter return/argument types match the SDK. Check required usage
        // before assigning; wgpu allocates these as private, hazard-tracked textures.
        unsafe {
            let required: [MTLTextureUsage; 5] = [
                msg_send![&*scaler, colorTextureUsage],
                msg_send![&*scaler, depthTextureUsage],
                msg_send![&*scaler, motionTextureUsage],
                MTLTextureUsage::ShaderRead,
                msg_send![&*scaler, outputTextureUsage],
            ];
            for (texture, usage) in natives.iter().zip(required) {
                if texture.storageMode() != MTLStorageMode::Private || texture.hazardTrackingMode() == MTLHazardTrackingMode::Untracked {
                    return Err("native_texture_storage_or_hazards_not_satisfied".into());
                }
                if !texture.usage().contains(usage) {
                    return Err("native_texture_usage_not_satisfied".into());
                }
            }
            let _: () = msg_send![&*scaler, setColorTexture: &*natives[0]];
            let _: () = msg_send![&*scaler, setDepthTexture: &*natives[1]];
            let _: () = msg_send![&*scaler, setMotionTexture: &*natives[2]];
            let _: () = msg_send![&*scaler, setExposureTexture: &*natives[3]];
            let _: () = msg_send![&*scaler, setOutputTexture: &*natives[4]];
            let _: () = msg_send![&*scaler, setInputContentWidth: width as usize];
            let _: () = msg_send![&*scaler, setInputContentHeight: height as usize];
            let _: () = msg_send![&*scaler, setDepthReversed: true];
            let _: () = msg_send![&*scaler, setPreExposure: 1.0_f32];
            let _: () = msg_send![&*scaler, setMotionVectorScaleX: width as f32];
            let _: () = msg_send![&*scaler, setMotionVectorScaleY: height as f32];
            let _: () = msg_send![&*scaler, setJitterOffsetX: 0.0_f32];
            let _: () = msg_send![&*scaler, setJitterOffsetY: 0.0_f32];
        }
        let views = textures.map(|t| t.create_view(&Default::default()));
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some(LABEL),
            source: wgpu::ShaderSource::Wgsl(include_str!("metalfx_interop.wgsl").into()),
        });
        let producer = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some(LABEL),
            layout: None,
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vertex"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: Some("produce"),
                compilation_options: Default::default(),
                targets: &[
                    wgpu::TextureFormat::Rgba16Float,
                    wgpu::TextureFormat::R32Float,
                    wgpu::TextureFormat::Rg16Float,
                ]
                .map(|format| {
                    Some(wgpu::ColorTargetState {
                        format,
                        blend: None,
                        write_mask: wgpu::ColorWrites::ALL,
                    })
                }),
            }),
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            multiview_mask: None,
            cache: None,
        });
        let consumer = device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some(LABEL),
            layout: None,
            module: &shader,
            entry_point: Some("consume"),
            compilation_options: Default::default(),
            cache: None,
        });
        let bytes = u64::from(width * 2) * u64::from(height * 2) * 16;
        let result = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some(LABEL),
            size: bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let readback = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some(LABEL),
            size: bytes * u64::from(FRAMES),
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });
        let consumer_bind = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some(LABEL),
            layout: &consumer.get_bind_group_layout(0),
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 1,
                    resource: wgpu::BindingResource::TextureView(&views[4]),
                },
                wgpu::BindGroupEntry {
                    binding: 2,
                    resource: result.as_entire_binding(),
                },
            ],
        });
        let mut commands = Vec::new();
        for frame in 0..FRAMES {
            let parameters = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some(LABEL),
                contents: bytemuck::cast_slice(&[width, height, frame, 0]),
                usage: wgpu::BufferUsages::UNIFORM,
            });
            let bind = device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some(LABEL),
                layout: &producer.get_bind_group_layout(0),
                entries: &[wgpu::BindGroupEntry {
                    binding: 0,
                    resource: parameters.as_entire_binding(),
                }],
            });
            let mut before = device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some(LABEL) });
            {
                let mut pass = before.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some(LABEL),
                    color_attachments: &views[..3].iter().map(|view| Some(attachment(view, 0.0))).collect::<Vec<_>>(),
                    ..Default::default()
                });
                pass.set_pipeline(&producer);
                pass.set_bind_group(0, &bind, &[]);
                pass.draw(0..3, 0..1);
            }
            // Initialize output explicitly so wgpu's later first-use clear cannot
            // overwrite the native write. This sentinel also powers skip-native.
            for (view, value) in [(&views[3], 1.0), (&views[4], 0.0)] {
                drop(before.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some(LABEL),
                    color_attachments: &[Some(attachment(view, value))],
                    ..Default::default()
                }));
            }
            // Raw encoders cannot call transition_resources: it selects wgpu's API.
            // Establish external access in the preceding wgpu buffer instead. All
            // resources remain alive until submission completion; no destroy calls.
            before.transition_resources(
                std::iter::empty(),
                textures.into_iter().enumerate().map(|(i, texture)| wgpu::TextureTransition {
                    texture,
                    selector: None,
                    state: if i == 4 {
                        wgpu::TextureUses::STORAGE_WRITE_ONLY
                    } else {
                        wgpu::TextureUses::RESOURCE
                    },
                }),
            );
            commands.push(before.finish());
            let mut native = device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some(LABEL) });
            // SAFETY: An exclusively raw encoder, with no active native passes. Do
            // not end/commit its buffer: wgpu owns submission on its original queue.
            // Same-queue tracked private textures order producer -> native -> consumer.
            unsafe {
                let _: () = msg_send![&*scaler, setReset: frame == 0 || frame == 3];
                native.as_hal_mut::<hal::api::Metal, _, _>(|raw| -> Result<()> {
                    let buffer = raw
                        .and_then(|r| r.raw_command_buffer())
                        .ok_or("native_command_buffer_unavailable")?;
                    if !skip_native {
                        let _: () = msg_send![&*scaler, encodeToCommandBuffer: buffer];
                    }
                    Ok(())
                })?;
            }
            commands.push(native.finish());
            let mut after = device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some(LABEL) });
            {
                let mut pass = after.begin_compute_pass(&wgpu::ComputePassDescriptor {
                    label: Some(LABEL),
                    ..Default::default()
                });
                pass.set_pipeline(&consumer);
                pass.set_bind_group(0, &consumer_bind, &[]);
                pass.dispatch_workgroups((width * 2).div_ceil(8), (height * 2).div_ceil(8), 1);
            }
            after.copy_buffer_to_buffer(&result, 0, &readback, u64::from(frame) * bytes, bytes);
            commands.push(after.finish());
        }
        let (send, receive) = mpsc::sync_channel(1);
        // One bounded diagnostic readback after all GPU work, never a frame-loop wait.
        queue.submit(commands);
        readback.slice(..).map_async(wgpu::MapMode::Read, move |status| {
            let _ = send.send(status);
        });
        if let Err(error) = device.poll(wgpu::PollType::Wait {
            submission_index: None,
            timeout: Some(Duration::from_secs(30)),
        }) {
            // A timeout does not prove completion. Retain native-only resources
            // until this diagnostic process exits rather than freeing in-flight
            // MetalFX history (not tracked by wgpu, with unretained commands).
            std::mem::forget((natives, scaler));
            return Err(error.into());
        }
        receive.recv_timeout(Duration::from_secs(1))??;
        let mapped = readback.slice(..).get_mapped_range()?;
        let max_error = verify(&mapped, width * 2, height * 2)?;
        drop(mapped);
        readback.unmap();
        // Keep native scaler/texture ownership through the bounded diagnostic wait.
        drop((natives, scaler));
        println!(
            "input={width}x{height}; output={}x{}; frames={FRAMES}; max_rgb_error={max_error:.9}",
            width * 2,
            height * 2
        );
        Ok(())
    }

    fn attachment(view: &wgpu::TextureView, value: f64) -> wgpu::RenderPassColorAttachment<'_> {
        wgpu::RenderPassColorAttachment {
            view,
            depth_slice: None,
            resolve_target: None,
            ops: wgpu::Operations {
                load: wgpu::LoadOp::Clear(wgpu::Color {
                    r: value,
                    g: value,
                    b: value,
                    a: 1.0,
                }),
                store: wgpu::StoreOp::Store,
            },
        }
    }

    fn verify(data: &[u8], width: u32, height: u32) -> Result<f32> {
        if data.len() as u64 != u64::from(width) * u64::from(height) * u64::from(FRAMES) * 16 {
            return Err("incomplete_output_readback".into());
        }
        let mut maximum = 0.0_f32;
        for (i, pixel) in data.as_chunks::<16>().0.iter().enumerate() {
            let values: [f32; 4] = std::array::from_fn(|c| {
                let offset = c * 4;
                f32::from_le_bytes([pixel[offset], pixel[offset + 1], pixel[offset + 2], pixel[offset + 3]])
            });
            if values.iter().any(|v| !v.is_finite()) {
                return Err("nonfinite_output".into());
            }
            let position = i as u32 % (width * height);
            let x = position % width;
            let y = position / width;
            // Filter ringing near the quadrant edges is not this interop test's
            // quality criterion. Every pixel is checked for finiteness, interiors
            // for expected colours, including both axes and every submitted frame.
            if x < 8 || y < 8 || x + 8 >= width || y + 8 >= height || x.abs_diff(width / 2) < 8 || y.abs_diff(height / 2) < 8 {
                continue;
            }
            let qx = f32::from(x >= width / 2);
            let qy = f32::from(y >= height / 2);
            let frame = i as u32 / (width * height);
            let rgb = if frame == 3 {
                [0.75 - qy * 0.25, 0.125 + qx * 0.25, 0.25]
            } else {
                [0.125 + qx * 0.25, 0.25 + qy * 0.25, 0.625]
            };
            let expected = [rgb[2], rgb[0] * 0.5, rgb[1] + 0.125];
            for channel in 0..3 {
                maximum = maximum.max((values[channel] - expected[channel]).abs());
            }
        }
        if maximum >= 0.03 {
            return Err(format!("unexpected_output_colour: max_error={maximum}").into());
        }
        Ok(maximum)
    }
}
