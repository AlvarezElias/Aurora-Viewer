// GFX-003 fixed-input image experiment. Offline file transfer, no viewer bridge.
import Foundation
import Metal
import MetalFX
import simd

enum StudyError: Error { case invalid(String) }
struct InputManifest: Decodable {
    let width: Int, height: Int
    let material_probes: Bool
    let world_to_view: [Float], view_to_clip: [Float]
    let jitter: [Int]
    let motion: String, depth: String
}
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw StudyError.invalid(message) }
}
let width = 640, height = 360, pixelCount = 640 * 360
func load(_ directory: URL, _ name: String) throws -> [SIMD4<Float>] {
    let data = try Data(contentsOf: directory.appendingPathComponent(name + ".rgba32f"))
    try require(data.count == pixelCount * 16, "invalid_size_\(name)")
    return try data.withUnsafeBytes { bytes in
        var result: [SIMD4<Float>] = []
        result.reserveCapacity(pixelCount)
        for i in 0..<pixelCount {
            let p = SIMD4<Float>((0..<4).map { bytes.loadUnaligned(fromByteOffset: i * 16 + $0 * 4, as: Float.self) })
            try require((0..<4).allSatisfy { p[$0].isFinite && abs(p[$0]) <= 65504 }, "nonfinite_or_unrepresentable_\(name)")
            result.append(p)
        }
        return result
    }
}
func writeImage(_ directory: URL, _ name: String, _ pixels: [SIMD4<Float>], guide: Bool = false) throws {
    var floats: [Float] = []
    var preview = Data("P6\n\(width) \(height)\n255\n".utf8)
    for p in pixels {
        floats.append(contentsOf: [p.x, p.y, p.z, p.w])
        for c in 0..<3 {
            let linear = max(0, min(1, p[c]))
            let shown = guide ? linear : (linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055)
            preview.append(UInt8(max(0, min(255, (shown * 255).rounded()))))
        }
    }
    try floats.withUnsafeBytes { try Data($0).write(to: directory.appendingPathComponent(name + ".rgba32f")) }
    try preview.write(to: directory.appendingPathComponent(name + ".ppm"))
}
func xyz(_ p: SIMD4<Float>) -> SIMD3<Float> { SIMD3(p.x, p.y, p.z) }
func decode(_ p: SIMD4<Float>) -> SIMD3<Float> {
    let x = p.x * 2 - 1, y = p.y * 2 - 1
    var n = SIMD3(x, y, 1 - abs(x) - abs(y))
    if n.z < 0 { n.x = (1 - abs(y)) * (x >= 0 ? 1 : -1); n.y = (1 - abs(x)) * (y >= 0 ? 1 : -1) }
    return simd_normalize(n)
}
func matrix(_ values: [Float]) throws -> simd_float4x4 {
    try require(values.count == 16 && values.allSatisfy(\.isFinite), "invalid_matrix")
    return simd_float4x4(columns: (SIMD4(values[0..<4]), SIMD4(values[4..<8]), SIMD4(values[8..<12]), SIMD4(values[12..<16])))
}
func metrics(_ pixels: [SIMD4<Float>], _ reference: [SIMD4<Float>], _ indices: [Int]) -> [String: Double] {
    let n = Double(max(indices.count * 3, 1))
    var error = 0.0, energy = 0.0
    for i in indices { for c in 0..<3 { error += pow(Double(pixels[i][c] - reference[i][c]), 2); energy += Double(pixels[i][c]) } }
    return ["rmse": sqrt(error / n), "mean_rgb": energy / n]
}
func emit(_ report: [String: Any], _ path: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
    try data.write(to: path)
    FileHandle.standardOutput.write(data); FileHandle.standardOutput.write(Data([10]))
}
@available(macOS 26.0, *)
func run(input: URL, output: URL, encode: Bool) throws {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let manifestData = try Data(contentsOf: input.appendingPathComponent("native-inputs.json"))
    let manifest = try JSONDecoder().decode(InputManifest.self, from: manifestData)
    try require(manifest.width == width && manifest.height == height, "invalid_extent")
    try require(manifest.material_probes, "material_probes_required")
    try require(manifest.jitter == [0, 0], "unexpected_jitter")
    try require(manifest.motion == "current_minus_previous_uv" && manifest.depth == "reverse_z_near_0.1", "unexpected_conventions")
    let view = try matrix(manifest.world_to_view), projection = try matrix(manifest.view_to_clip)
    let normal = try load(input, "guide-normal"), diffuse = try load(input, "guide-diffuse-roughness")
    let specular = try load(input, "guide-specular-id"), depthMotion = try load(input, "guide-depth-motion")
    let depth = try load(input, "native-depth"), packed = try load(input, "packed-normal")
    let source = try load(input, "source"), raw = try load(input, "raw"), filtered = try load(input, "filtered")
    let reference64 = try load(input, "reference64"), reference = try load(input, "reference128")
    var visible: [Int] = [], receiver: [Int] = [], clean: [Int] = [], counts = [Int](repeating: 0, count: 8)
    var maxNormalError: Float = 0, maxDecodeError: Float = 0, maxDepthError: Float = 0
    let inverseView = simd_inverse(view)
    let inverseViewProjection = simd_inverse(projection * view)
    let bounds: [(SIMD3<Float>, SIMD3<Float>)] = [
        (SIMD3(-1.5, -1.5, -0.1), SIMD3(1.5, 1.5, 0)),
        (SIMD3(-1.5, 1.5, 0), SIMD3(1.5, 1.6, 2)),
        (SIMD3(1.5, -1.5, 0), SIMD3(1.6, 1.5, 2)),
        (SIMD3(0.55, 0.55, 0), SIMD3(1.25, 1.25, 0.7)),
        (SIMD3(-1.1, -0.3, 0), SIMD3(-0.6, 0.2, 0.5)),
        (SIMD3(-0.3, -1, 0), SIMD3(0.2, -0.5, 0.35)),
        (SIMD3(0.5, -0.8, 0), SIMD3(0.9, -0.4, 0.4)),
    ]
    var maxGeometricDepthError: Float = 0
    var mappedRoughness = Set<Float>()
    var mappedNormalTilt: Float = 0
    for i in 0..<pixelCount {
        let valid = normal[i].w > 0.5
        try require(valid == (depth[i].x > 0) && valid == (source[i].w > 0.5), "visibility_mismatch")
        try require(depthMotion[i].y == 0 && depthMotion[i].z == 0, "nonstatic_motion")
        if !valid { continue }
        visible.append(i)
        try require(specular[i].w >= 1 && specular[i].w <= 7 && specular[i].w.rounded() == specular[i].w, "invalid_material_id")
        let id = Int(specular[i].w)
        try require(packed[i].x >= 0 && packed[i].x <= 1 && packed[i].y >= 0 && packed[i].y <= 1, "invalid_packed_normal")
        counts[id] += 1
        maxNormalError = max(maxNormalError, abs(simd_length(xyz(normal[i])) - 1))
        maxDecodeError = max(maxDecodeError, simd_length(decode(packed[i]) - xyz(normal[i])))
        try require((0..<3).allSatisfy { diffuse[i][$0] >= 0 && diffuse[i][$0] <= 1 && specular[i][$0] >= 0 && specular[i][$0] <= 1 }, "invalid_albedo")
        try require(diffuse[i].w >= 0 && diffuse[i].w <= 1, "invalid_linear_roughness")
        try require(depth[i].x > 0 && depth[i].x <= 1, "invalid_reverse_depth")
        // Independently project/reconstruct an unjittered primary-ray point.
        let uv = SIMD2<Float>((Float(i % width) + 0.5) / Float(width), (Float(i / width) + 0.5) / Float(height))
        let clip = SIMD4<Float>(uv.x * 2 - 1, 1 - uv.y * 2, depth[i].x, 1)
        var position = inverseViewProjection * clip
        position /= position.w
        let projected = projection * view * position
        maxDepthError = max(maxDepthError, abs(projected.z / projected.w - depth[i].x))
        try require(abs(depthMotion[i].x - depth[i].x) / depth[i].x < 0.001, "depth_guide_mismatch")
        let ray = xyz(inverseView * SIMD4<Float>(clip.x / projection[0].x, clip.y / projection[1].y, -1, 0))
        let origin = xyz(inverseView[3])
        var nearest: Float = .infinity
        for (lower, upper) in bounds {
            let a = (lower - origin) / ray, b = (upper - origin) / ray
            let near = simd_min(a, b), far = simd_max(a, b)
            let t = max(near.x, max(near.y, near.z))
            if t > 0 && t <= min(far.x, min(far.y, far.z)) { nearest = min(nearest, t) }
        }
        maxGeometricDepthError = max(maxGeometricDepthError, abs(depth[i].x - 0.1 / nearest))
        if id == 5 { try require(xyz(diffuse[i]) == .zero && abs(diffuse[i].w - 0.2) < 0.001, "metal_diffuse_or_roughness") }
        if id == 7 { try require(source[i].x >= 2, "emissive_not_hdr") }
        if id == 6 {
            mappedRoughness.insert(diffuse[i].w)
            let n = xyz(normal[i])
            mappedNormalTilt = max(mappedNormalTilt, 1 - max(abs(n.x), max(abs(n.y), abs(n.z))))
        }
        if id == 1 || id == 4 { receiver.append(i) }
        if id == 5 || id == 7 { clean.append(i) }
    }
    try require(mappedRoughness.count == 2 && mappedNormalTilt > 0.02, "mapped_detail_not_exercised")
    try require(counts[1...7].allSatisfy { $0 > 100 }, "missing_visible_material_probe")
    try require(maxNormalError < 0.001 && maxDecodeError < 0.005 && maxDepthError < 0.00001 && maxGeometricDepthError < 0.00001, "normal_or_depth_control_failed")
    // SDK contract: Aurora UV current-minus-previous becomes native previous-minus-current pixels.
    let motionControl = SIMD2<Float>(10 / Float(width), 10 / Float(height)) * SIMD2<Float>(-Float(width), -Float(height))
    try require(simd_length(motionControl - SIMD2<Float>(repeating: -10)) < 0.00001, "motion_sign_control")
    let compose: ([SIMD4<Float>]) -> [SIMD4<Float>] = { signal in
        (0..<pixelCount).map { i in SIMD4<Float>(xyz(source[i]) + xyz(diffuse[i]) * xyz(signal[i]), normal[i].w) }
    }
    let rawHDR = compose(raw), filteredHDR = compose(filtered), referenceHDR = compose(reference), reference64HDR = compose(reference64)
    try require([rawHDR, filteredHDR, referenceHDR, reference64HDR].allSatisfy { image in
        image.allSatisfy { p in (0..<4).allSatisfy { p[$0].isFinite && abs(p[$0]) <= 65504 } }
    }, "unrepresentable_composed_hdr")
    let rawError = metrics(rawHDR, referenceHDR, visible)["rmse"] ?? 0
    let convergence = metrics(reference64HDR, referenceHDR, visible)["rmse"] ?? 1
    try require(rawError > 0 && convergence < rawError * 0.1, "composed_reference_not_converged")
    try writeImage(output, "raw-hdr", rawHDR); try writeImage(output, "filtered-hdr", filteredHDR); try writeImage(output, "reference-hdr", referenceHDR)
    try writeImage(output, "normal", normal.map { SIMD4(xyz($0) * 0.5 + 0.5, $0.w) }, guide: true)
    try writeImage(output, "diffuse", diffuse); try writeImage(output, "specular", specular)
    try writeImage(output, "roughness", diffuse.map { SIMD4<Float>(repeating: $0.w) }, guide: true)
    try writeImage(output, "depth", depth.map { SIMD4<Float>(repeating: $0.x * 50) }, guide: true)
    try writeImage(output, "motion", depthMotion.map { SIMD4<Float>($0.y + 0.5, $0.z + 0.5, 0.5, 1) }, guide: true)
    let background = (0..<pixelCount).filter { normal[$0].w < 0.5 }
    let edges = visible.filter { i in
        let x = i % width, y = i / width
        return [x > 0 ? i - 1 : i, x + 1 < width ? i + 1 : i, y > 0 ? i - width : i, y + 1 < height ? i + width : i]
            .contains { specular[$0].w != specular[i].w }
    }
    var report: [String: Any] = ["status": "guides_passed", "encoded_frames": 0, "width": width, "height": height,
        "material_pixel_counts": counts, "mapped_roughness_levels": mappedRoughness.sorted(), "mapped_normal_max_tilt": mappedNormalTilt, "max_normal_length_error": maxNormalError, "max_packed_decode_error": maxDecodeError,
        "max_depth_roundtrip_error": maxDepthError, "max_geometric_depth_error": maxGeometricDepthError, "motion_pixels_control": [motionControl.x, motionControl.y],
        "motion_scope": "static_zero_motion_only; sign_arithmetic_control_not_live_motion_validation",
        "raw_visible": metrics(rawHDR, referenceHDR, visible), "filtered_visible": metrics(filteredHDR, referenceHDR, visible),
        "reference_64_128_rmse": convergence, "file_bridge_only": true, "display": "clamp_linear_then_srgb_no_exposure_gain"]
    try emit(report, output.appendingPathComponent("inspection.json"))
    guard encode else { return }
    guard let device = MTLCreateSystemDefaultDevice(), MTLFXTemporalDenoisedScalerDescriptor.supportsDevice(device),
          let queue = device.makeCommandQueue() else { throw StudyError.invalid("unsupported_device") }
    try require(MTLFXTemporalDenoisedScalerDescriptor.supportedInputContentMinScale(device: device) <= 1 && MTLFXTemporalDenoisedScalerDescriptor.supportedInputContentMaxScale(device: device) >= 1, "scale_1x_unavailable")
    let descriptor = MTLFXTemporalDenoisedScalerDescriptor()
    descriptor.inputWidth = width; descriptor.inputHeight = height; descriptor.outputWidth = width; descriptor.outputHeight = height
    descriptor.colorTextureFormat = .rgba16Float; descriptor.depthTextureFormat = .r32Float; descriptor.motionTextureFormat = .rg16Float
    descriptor.diffuseAlbedoTextureFormat = .rgba16Float; descriptor.specularAlbedoTextureFormat = .rgba16Float
    descriptor.normalTextureFormat = .rgba16Float; descriptor.roughnessTextureFormat = .r16Float; descriptor.outputTextureFormat = .rgba16Float
    descriptor.isAutoExposureEnabled = false; descriptor.requiresSynchronousInitialization = true
    descriptor.isReactiveMaskTextureEnabled = false; descriptor.isSpecularHitDistanceTextureEnabled = false
    descriptor.isDenoiseStrengthMaskTextureEnabled = false; descriptor.isTransparencyOverlayTextureEnabled = false
    guard let scaler = descriptor.makeTemporalDenoisedScaler(device: device) else { throw StudyError.invalid("creation_refused") }
    func texture(_ name: String, _ format: MTLPixelFormat, _ usage: MTLTextureUsage, w: Int = width, h: Int = height) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.resourceOptions = [.storageModePrivate, .hazardTrackingModeTracked]; d.usage = usage
        guard let t = device.makeTexture(descriptor: d) else { throw StudyError.invalid("allocation_\(name)") }
        t.label = "Test gfx-003-native-study \(name)"; return t
    }
    func upload(_ t: MTLTexture, _ pixels: [SIMD4<Float>], channels: Int, float32: Bool = false) throws {
        var data = Data()
        for p in pixels { for c in 0..<channels {
            if float32 { var v = p[c]; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
            else { var v = Float16(p[c]); withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        } }
        // Nonempty typed image data is checked before passing its address to Metal.
        let staging: MTLBuffer? = data.withUnsafeBytes { bytes in
            guard let address = bytes.baseAddress, !bytes.isEmpty else { return nil }
            return device.makeBuffer(bytes: address, length: bytes.count, options: .storageModeShared)
        }
        guard let buffer = staging,
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { throw StudyError.invalid("upload_failed") }
        let row = t.width * channels * (float32 ? 4 : 2)
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: row, sourceBytesPerImage: data.count,
            sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        try require(cb.status == .completed, "upload_completion_\(String(describing: cb.error))")
    }
    let colour = try texture("colour", .rgba16Float, scaler.colorTextureUsage)
    let depthTexture = try texture("depth", .r32Float, scaler.depthTextureUsage)
    let motion = try texture("motion", .rg16Float, scaler.motionTextureUsage)
    let diffuseTexture = try texture("diffuse", .rgba16Float, scaler.diffuseAlbedoTextureUsage)
    let specularTexture = try texture("specular", .rgba16Float, scaler.specularAlbedoTextureUsage)
    let normalTexture = try texture("normal", .rgba16Float, scaler.normalTextureUsage)
    let roughness = try texture("roughness", .r16Float, scaler.roughnessTextureUsage)
    let result = try texture("output", .rgba16Float, scaler.outputTextureUsage.union(.shaderRead))
    let exposure = try texture("exposure", .r16Float, .shaderRead, w: 1, h: 1)
    try upload(colour, rawHDR, channels: 4); try upload(depthTexture, depth, channels: 1, float32: true)
    try upload(motion, depthMotion.map { SIMD4<Float>(-$0.y * Float(width), -$0.z * Float(height), 0, 0) }, channels: 2)
    try upload(diffuseTexture, diffuse.map { SIMD4<Float>(xyz($0), 1) }, channels: 4)
    try upload(specularTexture, specular.map { SIMD4<Float>(xyz($0), 1) }, channels: 4)
    try upload(normalTexture, normal, channels: 4)
    try upload(roughness, diffuse.map { SIMD4<Float>(repeating: $0.w) }, channels: 1)
    try upload(exposure, [SIMD4<Float>(repeating: 1)], channels: 1)
    scaler.colorTexture = colour; scaler.depthTexture = depthTexture; scaler.motionTexture = motion
    scaler.diffuseAlbedoTexture = diffuseTexture; scaler.specularAlbedoTexture = specularTexture
    scaler.normalTexture = normalTexture; scaler.roughnessTexture = roughness; scaler.outputTexture = result; scaler.exposureTexture = exposure
    scaler.preExposure = 1; scaler.isDepthReversed = true; scaler.motionVectorScaleX = 1; scaler.motionVectorScaleY = 1
    scaler.jitterOffsetX = 0; scaler.jitterOffsetY = 0; scaler.worldToViewMatrix = view; scaler.viewToClipMatrix = projection
    var frames: [[String: Any]] = []
    let materialProbes = visible.filter { Int(specular[$0].w) == 6 }
    var firstOutput: [SIMD4<Float>] = []
    var resetError: Double?
    for frame in 0..<33 {
        guard let cb = queue.makeCommandBuffer() else { throw StudyError.invalid("command_buffer_failed") }
        scaler.shouldResetHistory = frame == 0 || frame == 32
        scaler.encode(commandBuffer: cb); cb.commit(); cb.waitUntilCompleted()
        try require(cb.status == .completed, "encode_completion_\(String(describing: cb.error))")
        if [0, 7, 31, 32].contains(frame) {
            guard let buffer = device.makeBuffer(length: pixelCount * 8, options: .storageModeShared),
                  let readback = queue.makeCommandBuffer(), let blit = readback.makeBlitCommandEncoder() else { throw StudyError.invalid("readback_failed") }
            blit.copy(from: result, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: width, height: height, depth: 1),
                to: buffer, destinationOffset: 0, destinationBytesPerRow: width * 8, destinationBytesPerImage: pixelCount * 8)
            blit.endEncoding(); readback.commit(); readback.waitUntilCompleted()
            try require(readback.status == .completed, "readback_completion")
            let bytes = UnsafeRawBufferPointer(start: buffer.contents(), count: pixelCount * 8)
            let pixels = (0..<pixelCount).map { i in SIMD4<Float>((0..<4).map { Float(bytes.loadUnaligned(fromByteOffset: i * 8 + $0 * 2, as: Float16.self)) }) }
            try require(pixels.allSatisfy { p in (0..<4).allSatisfy { p[$0].isFinite } }, "nonfinite_inference_output")
            if frame == 0 { firstOutput = pixels }
            if frame == 32 { resetError = metrics(pixels, firstOutput, visible)["rmse"] }
            try writeImage(output, "native-\(frame + 1)", pixels)
            frames.append(["frame": frame + 1, "visible": metrics(pixels, referenceHDR, visible), "receiver": metrics(pixels, referenceHDR, receiver), "clean_probes": metrics(pixels, referenceHDR, clean), "mapped_probe": metrics(pixels, referenceHDR, materialProbes), "background": metrics(pixels, referenceHDR, background), "edges": metrics(pixels, referenceHDR, edges)])
        }
    }
    report["status"] = "encoded_static_comparison"; report["encoded_frames"] = 33; report["frames"] = frames; report["gpu"] = device.name
    report["history_reset_rmse"] = resetError
    report["filtered_receiver"] = metrics(filteredHDR, referenceHDR, receiver); report["filtered_clean_probes"] = metrics(filteredHDR, referenceHDR, clean)
    report["filtered_edges"] = metrics(filteredHDR, referenceHDR, edges)
    report["filtered_background"] = metrics(filteredHDR, referenceHDR, background)
    report["filtered_mapped_probe"] = metrics(filteredHDR, referenceHDR, materialProbes)
    report["reference_receiver"] = metrics(referenceHDR, referenceHDR, receiver)
    report["scope"] = "fixed_pattern_still_1x_zero_jitter_no_timing_or_live_interop_claim"
    try emit(report, output.appendingPathComponent("comparison.json"))
}
let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 3 && ["--inspect-only", "--encode"].contains(args[2]) else {
    FileHandle.standardError.write(Data("usage: metalfx-denoising-study <input-directory> <output-directory> --inspect-only|--encode\n".utf8)); exit(2)
}
do {
    guard #available(macOS 26.0, *) else { throw StudyError.invalid("os_unavailable") }
    try run(input: URL(fileURLWithPath: args[0]), output: URL(fileURLWithPath: args[1]), encode: args[2] == "--encode")
} catch {
    FileHandle.standardError.write(Data("FAILED: \(error)\n".utf8)); exit(1)
}
