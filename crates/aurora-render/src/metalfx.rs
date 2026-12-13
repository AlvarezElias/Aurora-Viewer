//! Native temporal reconstruction on the renderer's Metal device and queue.
//! API/ABI: Apple's MTLFXTemporalScaler.h. The opt-in interop experiment proves
//! the separate wgpu/raw/wgpu command-buffer contract; see GFX-001's record.
//! The prepared motion is previous-minus-current UV, scaled to input pixels.
use crate::pipeline_cache::CachedPipelines;
use bytemuck::{Pod, Zeroable};
use objc2::{
    Message, msg_send,
    rc::Retained,
    runtime::{AnyClass, AnyObject, ProtocolObject},
    sel,
};
use objc2_metal::{MTLHazardTrackingMode, MTLPixelFormat, MTLResource, MTLStorageMode, MTLTexture, MTLTextureUsage};

// SAFETY: Link only the system framework; this block declares no C functions.
#[link(name = "MetalFX", kind = "framework")]
unsafe extern "C" {}

#[derive(Clone)]
struct NativeLifetime {
    scaler: Retained<AnyObject>,
    _textures: Vec<Retained<ProtocolObject<dyn MTLTexture>>>,
}
// SAFETY: MetalFX encoding is exclusively owned by the render thread, through
// `&mut MetalFx`. Moving ownership never adds concurrent selector calls. Clones
// passed to completion callbacks ONLY release references (Objective-C retain /
// release and Metal resource destruction are thread-safe), never encode. No Sync.
unsafe impl Send for NativeLifetime {}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Params {
    reproj: [[f32; 4]; 4],
    jitter_size: [f32; 4],
    motion: [f32; 4],
}

pub(crate) struct MetalFx {
    native: NativeLifetime,
    size: (u32, u32),
    display: (u32, u32),
    inputs: [wgpu::Texture; 4],
    exposure: wgpu::Texture,
    output: wgpu::Texture,
    resolved: wgpu::TextureView,
    depth: wgpu::TextureView,
    prepare: wgpu::RenderPipeline,
    resolve: wgpu::RenderPipeline,
    bindings: Option<(wgpu::BindGroup, wgpu::BindGroup)>,
    pub(crate) measured_bytes: u64,
    params: wgpu::Buffer,
    views: [wgpu::TextureView; 4],
    exposure_view: wgpu::TextureView,
    output_view: wgpu::TextureView,
    initialized: bool,
}

type Result<T> = std::result::Result<T, String>;

impl MetalFx {
    pub(crate) fn new(
        device: &wgpu::Device,
        size: (u32, u32),
        display: (u32, u32),
        depth_format: wgpu::TextureFormat,
        source: &crate::fsr::Inputs<'_>,
    ) -> Result<Self> {
        if std::env::var("AURORA_METALFX_DISABLE").is_ok_and(|s| s.trim() == "1") {
            return Err("disabled for this launch".into());
        }
        // SAFETY: Borrow the exact live wgpu Metal device; never destroy its handle.
        let raw = unsafe { device.as_hal::<wgpu::hal::api::Metal>() }.ok_or("not a Metal device")?;
        let metal = raw.raw_device().clone();
        drop(raw);
        let class = AnyClass::get(c"MTLFXTemporalScalerDescriptor").ok_or("MetalFX unavailable")?;
        // SAFETY: Class/descriptor selectors and argument types match the SDK.
        let (scaler, reactive) = unsafe {
            let supported: bool = msg_send![class, supportsDevice: &*metal];
            if !supported {
                return Err("unsupported device".into());
            }
            let descriptor: Retained<AnyObject> = msg_send![class, new];
            let _: () = msg_send![&*descriptor, setInputWidth: size.0 as usize];
            let _: () = msg_send![&*descriptor, setInputHeight: size.1 as usize];
            let _: () = msg_send![&*descriptor, setOutputWidth: display.0 as usize];
            let _: () = msg_send![&*descriptor, setOutputHeight: display.1 as usize];
            let _: () = msg_send![&*descriptor, setColorTextureFormat: MTLPixelFormat::RGBA16Float];
            let _: () = msg_send![&*descriptor, setDepthTextureFormat: MTLPixelFormat::R32Float];
            let _: () = msg_send![&*descriptor, setMotionTextureFormat: MTLPixelFormat::RG16Float];
            let _: () = msg_send![&*descriptor, setOutputTextureFormat: MTLPixelFormat::RGBA16Float];
            let _: () = msg_send![&*descriptor, setAutoExposureEnabled: false];
            // Added in macOS 14.4; leave it off on older supported systems.
            let reactive: bool = msg_send![&*descriptor, respondsToSelector: sel!(setReactiveMaskTextureEnabled:)];
            if reactive {
                let _: () = msg_send![&*descriptor, setReactiveMaskTextureEnabled: true];
                let _: () = msg_send![&*descriptor, setReactiveMaskTextureFormat: MTLPixelFormat::R8Unorm];
            }
            let scaler: Option<Retained<AnyObject>> = msg_send![&*descriptor, newTemporalScalerWithDevice: &*metal];
            (scaler.ok_or("scaler creation refused")?, reactive)
        };
        let make = |name: &str, size: (u32, u32), format, storage| {
            device.create_texture(&wgpu::TextureDescriptor {
                label: Some(name),
                size: wgpu::Extent3d {
                    width: size.0,
                    height: size.1,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format,
                usage: wgpu::TextureUsages::TEXTURE_BINDING
                    | wgpu::TextureUsages::RENDER_ATTACHMENT
                    | if storage {
                        wgpu::TextureUsages::STORAGE_BINDING
                    } else {
                        wgpu::TextureUsages::empty()
                    },
                view_formats: &[],
            })
        };
        let formats = [
            wgpu::TextureFormat::Rgba16Float,
            wgpu::TextureFormat::R32Float,
            wgpu::TextureFormat::Rg16Float,
            wgpu::TextureFormat::R8Unorm,
        ];
        let inputs = formats.map(|format| make("MetalFX input", size, format, false));
        let exposure = make("MetalFX exposure", (1, 1), wgpu::TextureFormat::R16Float, false);
        let output = make("MetalFX native output", display, wgpu::TextureFormat::Rgba16Float, true);
        let resolved =
            make("MetalFX resolved color and glow", display, wgpu::TextureFormat::Rgba16Float, false).create_view(&Default::default());
        let depth = make("MetalFX display depth", display, depth_format, false).create_view(&Default::default());
        let textures = inputs
            .iter()
            .chain([&exposure, &output])
            .map(|texture| {
                // SAFETY: Retain live wgpu textures, without destroying their native handles.
                let raw = unsafe { texture.as_hal::<wgpu::hal::api::Metal>() }.ok_or("invalid Metal texture")?;
                Ok(raw.raw_handle().retain())
            })
            .collect::<Result<Vec<_>>>()?;
        // SAFETY: Usage/getter/setter ABIs match the SDK. Formats/dimensions agree
        // with the descriptor; no borrowed native handle outlives its owner.
        unsafe {
            let usages: [MTLTextureUsage; 6] = [
                msg_send![&*scaler, colorTextureUsage],
                msg_send![&*scaler, depthTextureUsage],
                msg_send![&*scaler, motionTextureUsage],
                if reactive {
                    msg_send![&*scaler, reactiveTextureUsage]
                } else {
                    MTLTextureUsage::ShaderRead
                },
                MTLTextureUsage::ShaderRead,
                msg_send![&*scaler, outputTextureUsage],
            ];
            for (texture, required) in textures.iter().zip(usages) {
                if !texture.usage().contains(required)
                    || texture.storageMode() != MTLStorageMode::Private
                    || texture.hazardTrackingMode() == MTLHazardTrackingMode::Untracked
                {
                    return Err("native texture usage/storage requirements refused".into());
                }
            }
            let _: () = msg_send![&*scaler, setColorTexture: &*textures[0]];
            let _: () = msg_send![&*scaler, setDepthTexture: &*textures[1]];
            let _: () = msg_send![&*scaler, setMotionTexture: &*textures[2]];
            if reactive {
                let _: () = msg_send![&*scaler, setReactiveMaskTexture: &*textures[3]];
            }
            let _: () = msg_send![&*scaler, setExposureTexture: &*textures[4]];
            let _: () = msg_send![&*scaler, setOutputTexture: &*textures[5]];
            let _: () = msg_send![&*scaler, setInputContentWidth: size.0 as usize];
            let _: () = msg_send![&*scaler, setInputContentHeight: size.1 as usize];
            let _: () = msg_send![&*scaler, setDepthReversed: true];
            let _: () = msg_send![&*scaler, setPreExposure: 1.0_f32];
            let _: () = msg_send![&*scaler, setMotionVectorScaleX: size.0 as f32];
            let _: () = msg_send![&*scaler, setMotionVectorScaleY: size.1 as f32];
        }
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("MetalFX inputs and resolve"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/metalfx.wgsl").into()),
        });
        let pipeline = |entry, targets: &[Option<wgpu::ColorTargetState>], depth_stencil| {
            device.create_render_pipeline_cached(&wgpu::RenderPipelineDescriptor {
                label: Some(entry),
                layout: None,
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some("vertex"),
                    buffers: &[],
                    compilation_options: Default::default(),
                },
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some(entry),
                    targets,
                    compilation_options: Default::default(),
                }),
                primitive: Default::default(),
                depth_stencil,
                multisample: Default::default(),
                multiview_mask: None,
                cache: None,
            })
        };
        let target = |format| {
            Some(wgpu::ColorTargetState {
                format,
                blend: None,
                write_mask: wgpu::ColorWrites::ALL,
            })
        };
        let prepare = pipeline("prepare", &formats.map(target), None);
        let resolve = pipeline(
            "resolve",
            &[target(wgpu::TextureFormat::Rgba16Float)],
            Some(wgpu::DepthStencilState {
                format: depth_format,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::Always),
                stencil: Default::default(),
                bias: Default::default(),
            }),
        );
        let params = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("MetalFX frame"),
            size: std::mem::size_of::<Params>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let output_view = output.create_view(&Default::default());
        log::info!(
            "MetalFX temporal ready: {}x{} -> {}x{}, reactive mask {reactive}",
            size.0,
            size.1,
            display.0,
            display.1
        );
        let views = inputs.each_ref().map(|t| t.create_view(&Default::default()));
        let exposure_view = exposure.create_view(&Default::default());
        let mut context = Self {
            native: NativeLifetime {
                scaler,
                _textures: textures,
            },
            size,
            display,
            inputs,
            exposure,
            output,
            resolved,
            depth,
            prepare,
            resolve,
            bindings: None,
            measured_bytes: 0,
            params,
            views,
            exposure_view,
            output_view,
            initialized: false,
        };
        context.bind(device, source);
        Ok(context)
    }

    /// Keep only private resources. Neither the previous scene nor its motion
    /// targets may be pinned by an idle thumbnail. Submitted work still owns
    /// its bindings through wgpu and the native completion lease.
    pub(crate) fn park(mut self) -> Self {
        self.bindings = None;
        self.initialized = false;
        self
    }

    pub(crate) fn matches(&self, size: (u32, u32), display: (u32, u32)) -> bool {
        (self.size, self.display) == (size, display)
    }

    pub(crate) fn bind(&mut self, device: &wgpu::Device, source: &crate::fsr::Inputs<'_>) {
        let tex = |binding, view| wgpu::BindGroupEntry {
            binding,
            resource: wgpu::BindingResource::TextureView(view),
        };
        let prepare_bind = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("MetalFX inputs"),
            layout: &self.prepare.get_bind_group_layout(0),
            entries: &[
                tex(0, source.color),
                tex(1, source.depth),
                tex(2, source.motion),
                tex(3, source.opaque),
                wgpu::BindGroupEntry {
                    binding: 4,
                    resource: self.params.as_entire_binding(),
                },
            ],
        });
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        });
        let resolve_bind = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("MetalFX glow and depth"),
            layout: &self.resolve.get_bind_group_layout(0),
            entries: &[
                tex(0, source.color),
                tex(1, source.depth),
                tex(5, &self.output_view),
                wgpu::BindGroupEntry {
                    binding: 6,
                    resource: wgpu::BindingResource::Sampler(&sampler),
                },
            ],
        });
        self.bindings = Some((prepare_bind, resolve_bind));
    }

    pub(crate) fn output(&self) -> &wgpu::TextureView {
        &self.resolved
    }
    pub(crate) fn display_depth(&self) -> &wgpu::TextureView {
        &self.depth
    }
    pub(crate) fn display_size(&self) -> (u32, u32) {
        self.display
    }

    pub(crate) fn encode(
        &mut self,
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        post: &mut wgpu::CommandEncoder,
        frame: &crate::fsr::FrameInputs,
    ) -> Result<[wgpu::CommandBuffer; 2]> {
        let (prepare_bind, resolve_bind) = self.bindings.as_ref().ok_or("missing MetalFX scene bindings")?;
        let params = Params {
            reproj: frame.motion_reproj,
            jitter_size: [frame.jitter.x, frame.jitter.y, self.size.0 as f32, self.size.1 as f32],
            motion: [f32::from(frame.motion_on), 0.0, 0.0, 0.0],
        };
        queue.write_buffer(&self.params, 0, bytemuck::bytes_of(&params));
        let mut before = device.create_command_encoder(&wgpu::CommandEncoderDescriptor {
            label: Some("MetalFX prepare"),
        });
        {
            let mut pass = before.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("MetalFX prepare"),
                color_attachments: &self.views.each_ref().map(|v| Some(attachment(v, 0.0))),
                ..Default::default()
            });
            pass.set_pipeline(&self.prepare);
            pass.set_bind_group(0, prepare_bind, &[]);
            pass.draw(0..3, 0..1);
        }
        if !self.initialized {
            for (view, value) in [(&self.exposure_view, 1.0), (&self.output_view, 0.0)] {
                drop(before.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some("MetalFX initialize"),
                    color_attachments: &[Some(attachment(view, value))],
                    ..Default::default()
                }));
            }
        }
        before.transition_resources(
            std::iter::empty(),
            self.inputs
                .iter()
                .chain([&self.exposure, &self.output])
                .enumerate()
                .map(|(i, texture)| wgpu::TextureTransition {
                    texture,
                    selector: None,
                    state: if i == 5 {
                        wgpu::TextureUses::STORAGE_WRITE_ONLY
                    } else {
                        wgpu::TextureUses::RESOURCE
                    },
                }),
        );
        let mut native = device.create_command_encoder(&wgpu::CommandEncoderDescriptor {
            label: Some("MetalFX native"),
        });
        // Apple's integration guide maps pixel jitter (x right, y down) to
        // clip offset (2*x/width, -2*y/height), exactly the raster displacement
        // already supplied by the renderer. Negating it misaligns the history.
        let jitter = frame.jitter;
        // SAFETY: Only this thread encodes this scaler; prepared resources and
        // its history survive submission through the completion lease below.
        // The raw encoder is exclusive and wgpu alone finishes/submits it.
        unsafe {
            let scaler = &*self.native.scaler;
            let _: () = msg_send![scaler, setReset: frame.reset || !self.initialized];
            let _: () = msg_send![scaler, setJitterOffsetX: jitter.x];
            let _: () = msg_send![scaler, setJitterOffsetY: jitter.y];
            native.as_hal_mut::<wgpu::hal::api::Metal, _, _>(|encoder| -> Result<()> {
                let buffer = encoder.and_then(|e| e.raw_command_buffer()).ok_or("MetalFX encoder unavailable")?;
                let _: () = msg_send![scaler, encodeToCommandBuffer: buffer];
                Ok(())
            })?;
        }
        {
            let mut pass = post.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("MetalFX preserve glow and display depth"),
                color_attachments: &[Some(attachment(&self.resolved, 0.0))],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.depth,
                    depth_ops: Some(wgpu::Operations {
                        load: wgpu::LoadOp::Clear(0.0),
                        store: wgpu::StoreOp::Store,
                    }),
                    stencil_ops: None,
                }),
                ..Default::default()
            });
            pass.set_pipeline(&self.resolve);
            pass.set_bind_group(0, resolve_bind, &[]);
            pass.draw(0..3, 0..1);
        }
        Ok([before.finish(), native.finish()])
    }

    /// Called only after the queue submitted this frame. Old contexts may be
    /// replaced on resize/settings changes before the GPU reaches their frame.
    pub(crate) fn submitted(&mut self, queue: &wgpu::Queue) {
        self.initialized = true;
        let lease = self.native.clone();
        queue.on_submitted_work_done(move || drop(lease));
    }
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
                a: value,
            }),
            store: wgpu::StoreOp::Store,
        },
    }
}
