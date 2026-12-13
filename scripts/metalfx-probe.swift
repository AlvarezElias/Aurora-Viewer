// GFX-001: isolated native API probe, not part of the viewer or a benchmark.
// API contract: MetalFX/MTLFXTemporalScaler.h and Apple's descriptor documentation.
// No grid, cache assets, viewer settings, external dependencies or model files.
import Darwin
import Foundation
import Metal
import MetalFX

enum ProbeError: Error {
    case refused(String)
}

func emit(_ report: [String: Any], code: Int32) -> Never {
    do {
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([10]))
    } catch {
        FileHandle.standardError.write(Data("Cannot serialize probe result\n".utf8))
        exit(1)
    }
    exit(code)
}

// All probe resources are tracked, private textures on one device/queue.
// Allocation happens once; nothing is shared with wgpu in this first experiment.
@available(macOS 13.0, *)
func smoke(device: MTLDevice, report initial: [String: Any]) throws -> [String: Any] {
    var report = initial
    let width = 320, height = 180, outputWidth = 640, outputHeight = 360
    if #available(macOS 14.0, *) {
        let minScale = MTLFXTemporalScalerDescriptor.supportedInputContentMinScale(device: device)
        let maxScale = MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device: device)
        guard minScale <= 2 && maxScale >= 2 else {
            throw ProbeError.refused("probe_scale_unsupported")
        }
    }
    let descriptor = MTLFXTemporalScalerDescriptor()
    descriptor.inputWidth = width
    descriptor.inputHeight = height
    descriptor.outputWidth = outputWidth
    descriptor.outputHeight = outputHeight
    descriptor.colorTextureFormat = .rgba16Float
    descriptor.depthTextureFormat = .r32Float
    descriptor.motionTextureFormat = .rg16Float
    descriptor.outputTextureFormat = .rgba16Float
    descriptor.isAutoExposureEnabled = false
    // Compilation belongs to initialization, before encoding the bounded workload.
    descriptor.requiresSynchronousInitialization = true
    guard let scaler = descriptor.makeTemporalScaler(device: device) else {
        throw ProbeError.refused("scaler_creation_refused")
    }
    guard let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer() else {
        throw ProbeError.refused("command_allocation_refused")
    }
    commands.label = "Test gfx-001-metalfx native probe [AUTOMATION - DO NOT TOUCH]"

    func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        // resourceOptions also sets storageMode; keep both flags in the same
        // assignment so tracked hazards do not reset private storage to shared.
        desc.resourceOptions = [.storageModePrivate, .hazardTrackingModeTracked]
        desc.usage = usage
        guard let value = device.makeTexture(descriptor: desc) else {
            throw ProbeError.refused("texture_allocation_refused")
        }
        return value
    }
    let color = try texture(.rgba16Float, width, height, scaler.colorTextureUsage.union(.renderTarget))
    let depth = try texture(.r32Float, width, height, scaler.depthTextureUsage.union(.renderTarget))
    let motion = try texture(.rg16Float, width, height, scaler.motionTextureUsage.union(.renderTarget))
    let exposure = try texture(.r16Float, 1, 1, [.shaderRead, .renderTarget])
    let output = try texture(.rgba16Float, outputWidth, outputHeight, scaler.outputTextureUsage)
    // Swift may end local lifetimes after their last use. Keep the complete
    // native context alive until this function exits, including on a refusal.
    defer { withExtendedLifetime((scaler, queue, commands, color, depth, motion, exposure, output)) {} }
    func clear(_ target: MTLTexture, _ value: MTLClearColor) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = value
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            throw ProbeError.refused("clear_encoder_refused")
        }
        encoder.endEncoding()
    }
    try clear(color, MTLClearColorMake(0.25, 0.5, 0.75, 1))
    try clear(depth, MTLClearColorMake(0.5, 0, 0, 0))
    try clear(motion, MTLClearColorMake(0, 0, 0, 0))
    try clear(exposure, MTLClearColorMake(1, 0, 0, 0))
    scaler.colorTexture = color
    scaler.depthTexture = depth
    scaler.motionTexture = motion
    scaler.exposureTexture = exposure
    scaler.outputTexture = output
    scaler.inputContentWidth = width
    scaler.inputContentHeight = height
    scaler.isDepthReversed = true
    scaler.preExposure = 1
    scaler.motionVectorScaleX = 1
    scaler.motionVectorScaleY = 1
    scaler.jitterOffsetX = 0
    scaler.jitterOffsetY = 0

    // First use, history reuse, then an explicit cut/reset to a different colour.
    // Every encode and the final copy are ordered in the same command buffer.
    for frame in 0..<4 {
        if frame == 3 {
            try clear(color, MTLClearColorMake(0.75, 0.25, 0.5, 1))
        }
        scaler.reset = frame == 0 || frame == 3
        scaler.encode(commandBuffer: commands)
    }

    // One diagnostic readback, not a proposed production frame-loop operation.
    let bytesPerRow = outputWidth * 8
    let byteCount = bytesPerRow * outputHeight
    guard let readback = device.makeBuffer(length: byteCount, options: .storageModeShared),
          let blit = commands.makeBlitCommandEncoder() else {
        throw ProbeError.refused("readback_allocation_refused")
    }
    blit.copy(from: output, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
              sourceSize: MTLSize(width: outputWidth, height: outputHeight, depth: 1), to: readback,
              destinationOffset: 0, destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: byteCount)
    blit.endEncoding()
    let completed = DispatchSemaphore(value: 0)
    commands.addCompletedHandler { _ in completed.signal() }
    commands.commit()
    // Bounded diagnostic wait. Production integration must use normal asynchronous
    // wgpu submission, preserve resource lifetimes and perform no CPU pixel readback.
    guard completed.wait(timeout: .now() + 30) == .success else {
        throw ProbeError.refused("gpu_completion_timeout")
    }
    guard commands.status == .completed else {
        throw ProbeError.refused("gpu_command_failed")
    }
    // Only inspect completed work. Scan the entire image, not an unrepresentative texel.
    let pixels = readback.contents().bindMemory(to: UInt16.self, capacity: byteCount / 2)
    let expected: [Float] = [0.75, 0.25, 0.5]
    var maxError: Float = 0
    for pixel in 0..<(outputWidth * outputHeight) {
        for channel in 0..<3 {
            let value = Float(Float16(bitPattern: pixels[pixel * 4 + channel]))
            guard value.isFinite else { throw ProbeError.refused("nonfinite_output") }
            maxError = max(maxError, abs(value - expected[channel]))
        }
    }
    guard maxError < 0.03 else { throw ProbeError.refused("unexpected_output_colour") }
    report["outcome"] = "native_smoke_passed"
    report["input_size"] = [width, height]
    report["output_size"] = [outputWidth, outputHeight]
    report["encoded_frames"] = 4
    report["reset_frames"] = [0, 3]
    report["max_rgb_absolute_error"] = maxError
    report["wgpu_interoperability_tested"] = false
    report["performance_measured"] = false
    return report
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 1, ["support", "smoke", "simulate-unsupported"].contains(arguments[0]) else {
    emit(["outcome": "invalid_arguments", "usage": "metalfx-probe.swift support|smoke|simulate-unsupported"], code: 1)
}
let mode = arguments[0]
var report: [String: Any] = [
    "probe": "GFX-001 native MetalFX temporal scaler",
    "mode": mode,
    "os": ProcessInfo.processInfo.operatingSystemVersionString,
    "system_memory_bytes": ProcessInfo.processInfo.physicalMemory,
    "viewer_modified": false,
    "fallback": "keep_existing_renderer",
]
guard #available(macOS 13.0, *) else {
    report["outcome"] = "unsupported_os"
    emit(report, code: 2)
}
if mode == "simulate-unsupported" {
    report["outcome"] = "simulated_unsupported_device"
    report["simulated"] = true
    emit(report, code: 2)
}
guard let device = MTLCreateSystemDefaultDevice() else {
    report["outcome"] = "no_metal_device"
    emit(report, code: 2)
}
report["device"] = device.name
let supported = MTLFXTemporalScalerDescriptor.supportsDevice(device)
report["supports_temporal_scaler"] = supported
guard supported else {
    report["outcome"] = "unsupported_device"
    emit(report, code: 2)
}
if #available(macOS 14.0, *) {
    report["supported_scale_min"] = MTLFXTemporalScalerDescriptor.supportedInputContentMinScale(device: device)
    report["supported_scale_max"] = MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device: device)
}
if mode == "support" {
    report["outcome"] = "supported"
    emit(report, code: 0)
}
do {
    emit(try autoreleasepool { try smoke(device: device, report: report) }, code: 0)
} catch ProbeError.refused(let reason) {
    report["outcome"] = reason
    emit(report, code: 1)
} catch {
    report["outcome"] = "probe_failed"
    emit(report, code: 1)
}
