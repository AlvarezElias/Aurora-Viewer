// GFX-003 capability/allocation probe. No viewer, assets, credentials or inference.
import Foundation
import Metal
import MetalFX

enum ProbeError: Error {
    case refused(String)
}

func emit(_ value: [String: Any]) throws {
    let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([10]))
}

@available(macOS 26.0, *)
func candidate(device: MTLDevice, scale: Double) throws -> [String: Any] {
    let width = 640, height = 360
    let outputWidth = Int(Double(width) * scale), outputHeight = Int(Double(height) * scale)
    let descriptor = MTLFXTemporalDenoisedScalerDescriptor()
    descriptor.inputWidth = width
    descriptor.inputHeight = height
    descriptor.outputWidth = outputWidth
    descriptor.outputHeight = outputHeight
    descriptor.colorTextureFormat = .rgba16Float
    descriptor.depthTextureFormat = .r32Float
    descriptor.motionTextureFormat = .rg16Float
    descriptor.diffuseAlbedoTextureFormat = .rgba16Float
    descriptor.specularAlbedoTextureFormat = .rgba16Float
    descriptor.normalTextureFormat = .rgba16Float
    descriptor.roughnessTextureFormat = .r16Float
    descriptor.outputTextureFormat = .rgba16Float
    descriptor.isAutoExposureEnabled = false
    descriptor.isReactiveMaskTextureEnabled = false
    descriptor.isSpecularHitDistanceTextureEnabled = false
    descriptor.isDenoiseStrengthMaskTextureEnabled = false
    descriptor.isTransparencyOverlayTextureEnabled = false
    descriptor.requiresSynchronousInitialization = true
    guard let scaler = descriptor.makeTemporalDenoisedScaler(device: device) else {
        throw ProbeError.refused("descriptor_creation_refused")
    }

    // Extras model GPU preparation/material writes and downstream sampling.
    // The framework's required usage is always retained. As in the fork's
    // temporal probe, set storage and tracked hazards together: setting
    // resourceOptions separately can otherwise restore shared storage.
    let specs: [(String, MTLPixelFormat, Int, Int, MTLTextureUsage, MTLTextureUsage)] = [
        ("colour", .rgba16Float, width, height, scaler.colorTextureUsage, .renderTarget),
        ("depth", .r32Float, width, height, scaler.depthTextureUsage, .shaderWrite),
        ("motion", .rg16Float, width, height, scaler.motionTextureUsage, .shaderWrite),
        ("diffuse_albedo", .rgba16Float, width, height, scaler.diffuseAlbedoTextureUsage, .renderTarget),
        ("specular_albedo", .rgba16Float, width, height, scaler.specularAlbedoTextureUsage, .renderTarget),
        ("normal", .rgba16Float, width, height, scaler.normalTextureUsage, .renderTarget),
        ("roughness", .r16Float, width, height, scaler.roughnessTextureUsage, .shaderWrite),
        ("output", .rgba16Float, outputWidth, outputHeight, scaler.outputTextureUsage, .shaderRead),
    ]
    var textures: [MTLTexture] = []
    var inputs: [[String: Any]] = []
    for (name, format, w, h, required, extra) in specs {
        let specification = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: w, height: h, mipmapped: false)
        specification.resourceOptions = [.storageModePrivate, .hazardTrackingModeTracked]
        specification.usage = required.union(extra)
        guard let texture = device.makeTexture(descriptor: specification) else {
            throw ProbeError.refused("texture_allocation_refused_\(name)")
        }
        texture.label = "Test gfx-003-denoising-probe \(name)"
        guard texture.storageMode == .private,
              texture.hazardTrackingMode == .tracked,
              texture.pixelFormat == format, texture.width == w, texture.height == h,
              texture.usage.isSuperset(of: required) else {
            throw ProbeError.refused("texture_contract_mismatch_\(name)")
        }
        textures.append(texture)
        inputs.append([
            "input": name, "format_raw": texture.pixelFormat.rawValue,
            "width": texture.width, "height": texture.height,
            "required_usage": required.rawValue, "allocated_usage": texture.usage.rawValue,
            "private_storage": true, "tracked_hazards": true,
        ])
    }
    scaler.colorTexture = textures[0]
    scaler.depthTexture = textures[1]
    scaler.motionTexture = textures[2]
    scaler.diffuseAlbedoTexture = textures[3]
    scaler.specularAlbedoTexture = textures[4]
    scaler.normalTexture = textures[5]
    scaler.roughnessTexture = textures[6]
    scaler.outputTexture = textures[7]
    // There is deliberately no encode call: these textures contain no
    // validated scene/material data, so inference would prove no quality.
    defer { withExtendedLifetime((scaler, textures)) {} }
    return [
        "scale": scale, "status": "created_and_allocated", "inputs": inputs,
        "encoded_frames": 0,
    ]
}

func run(forceUnsupported: Bool) throws -> [String: Any] {
    var report: [String: Any] = [
        "probe": "gfx-003-denoised-scaler-capabilities",
        "os": ProcessInfo.processInfo.operatingSystemVersionString,
        "forced_unsupported": forceUnsupported, "encoded_frames": 0,
    ]
    guard #available(macOS 26.0, *) else {
        report["status"] = "os_unavailable"
        report["created_scalers"] = 0
        return report
    }
    guard let device = MTLCreateSystemDefaultDevice() else {
        throw ProbeError.refused("no_metal_device")
    }
    report["gpu"] = device.name
    let supported = MTLFXTemporalDenoisedScalerDescriptor.supportsDevice(device)
    report["supports_device"] = supported
    report["supports_metal4_fx"] = MTLFXTemporalDenoisedScalerDescriptor.supportsMetal4FX(device)
    guard supported && !forceUnsupported else {
        report["status"] = "gated_unsupported"
        report["created_scalers"] = 0
        return report
    }
    let minimum = MTLFXTemporalDenoisedScalerDescriptor.supportedInputContentMinScale(device: device)
    let maximum = MTLFXTemporalDenoisedScalerDescriptor.supportedInputContentMaxScale(device: device)
    report["scale_min"] = minimum
    report["scale_max"] = maximum
    var cases: [[String: Any]] = []
    for scale in [1.0, 1.5] {
        if Float(scale) < minimum || Float(scale) > maximum {
            cases.append(["scale": scale, "status": "outside_reported_scale_range"])
            continue
        }
        do {
            cases.append(try candidate(device: device, scale: scale))
        } catch {
            cases.append(["scale": scale, "status": "refused", "reason": String(describing: error)])
        }
    }
    let count = cases.filter { ($0["status"] as? String) == "created_and_allocated" }.count
    report["created_scalers"] = count
    report["cases"] = cases
    report["status"] = count > 0 ? "capability_probe_passed" : "no_candidate_created"
    return report
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.isEmpty || arguments == ["--force-unsupported"] else {
    FileHandle.standardError.write(Data("usage: metalfx-denoising-probe [--force-unsupported]\n".utf8))
    exit(2)
}
do {
    let report = try run(forceUnsupported: arguments == ["--force-unsupported"])
    try emit(report)
    if (report["status"] as? String) == "no_candidate_created" { exit(1) }
} catch {
    try? emit(["status": "failed", "reason": String(describing: error), "encoded_frames": 0])
    exit(1)
}
