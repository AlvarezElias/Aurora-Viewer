import CoreGraphics
import Darwin
import DLSSCore
import DLSSMLX
import Foundation
import ImageIO
import Metal
import MLX
import UniformTypeIdentifiers

enum ExperimentError: Error {
    case invalid(String)
}

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func milliseconds(_ start: UInt64) -> Double { Double(now() - start) / 1_000_000 }

func memory() -> [String: Any] {
    var usage = rusage()
    let status = getrusage(RUSAGE_SELF, &usage)
    var values: [String: Any] = [
        "max_rss_method": "getrusage(RUSAGE_SELF).ru_maxrss; bytes on Darwin; process lifetime high-water",
        "metal_allocated_method": "MTLDevice.currentAllocatedSize; point sample, not peak or total unified memory",
    ]
    if status == 0 { values["process_max_rss_bytes"] = usage.ru_maxrss }
    let mlx = Memory.snapshot()
    values["mlx_active_bytes"] = mlx.activeMemory
    values["mlx_cache_bytes"] = mlx.cacheMemory
    values["mlx_peak_active_bytes"] = mlx.peakMemory
    values["mlx_memory_method"] = "MLX Memory.snapshot(); allocator statistics; cumulative peak active, excludes cache and other processes"
    if let device = MTLCreateSystemDefaultDevice() {
        values["metal_current_allocated_bytes"] = device.currentAllocatedSize
    }
    return values
}

func readImage(_ url: URL) throws -> HostTensor {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { throw ExperimentError.invalid("Cannot decode sRGB image: \(url.lastPathComponent)") }
    let width = image.width, height = image.height
    guard width == 512, height == 320 else {
        throw ExperimentError.invalid("Expected fixed 512x320 fixtures")
    }
    var rgba = [UInt8](repeating: 255, count: width * height * 4)
    let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(
            data: bytes.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    guard drawn else { throw ExperimentError.invalid("Cannot rasterize image") }
    var rgb = [Float](repeating: 0, count: width * height * 3)
    for pixel in 0..<(width * height) {
        for channel in 0..<3 { rgb[pixel * 3 + channel] = Float(rgba[pixel * 4 + channel]) / 255 }
    }
    return try HostTensor(
        descriptor: TensorDescriptor(name: "color", shape: [1, height, width, 3], dataType: .float32, layout: .nhwc),
        bytes: rgb.withUnsafeBytes { Data($0) }
    )
}

func writeImage(_ tensor: HostTensor, to url: URL) throws {
    guard tensor.descriptor.shape == [1, 320, 512, 3],
          tensor.descriptor.dataType == .float32 else {
        throw ExperimentError.invalid("Unexpected model output shape/type")
    }
    var rgba = [UInt8](repeating: 255, count: 512 * 320 * 4)
    try tensor.bytes.withUnsafeBytes { raw in
        for pixel in 0..<(512 * 320) {
            for channel in 0..<3 {
                let value = raw.loadUnaligned(fromByteOffset: (pixel * 3 + channel) * 4, as: Float.self)
                guard value.isFinite else { throw ExperimentError.invalid("Nonfinite model output") }
                rgba[pixel * 4 + channel] = UInt8((min(1, max(0, value)) * 255).rounded())
            }
        }
    }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let provider = CGDataProvider(data: Data(rgba) as CFData),
          let image = CGImage(
              width: 512, height: 320, bitsPerComponent: 8, bitsPerPixel: 32,
              bytesPerRow: 512 * 4, space: space,
              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          ),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw ExperimentError.invalid("Cannot encode output image") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw ExperimentError.invalid("Cannot finish PNG") }
}

func writeJSON(_ value: [String: Any], to url: URL) throws {
    try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
}

@main
struct Benchmark {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("GFX-004: \(error)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.count == 3, args[0] == "--image-controls" {
            let source = URL(fileURLWithPath: args[1], isDirectory: true)
            let destination = URL(fileURLWithPath: args[2], isDirectory: true)
            guard !FileManager.default.fileExists(atPath: destination.path) else {
                throw ExperimentError.invalid("Control directory already exists")
            }
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            for name in ["interior", "exterior", "avatar"] {
                try writeImage(readImage(source.appendingPathComponent("\(name).png")), to: destination.appendingPathComponent("\(name).png"))
            }
            try writeJSON(["status": "image-io-control-only; no model inference"], to: destination.appendingPathComponent("controls.json"))
            return
        }
        if args == ["--probe"] {
            // A scalar MLX GPU operation checks the runtime only. It is never an image/model result.
            let sum = Device.withDefaultDevice(.gpu) { MLX.sum(MLXArray([Float(1), 2, 3])).item(Float.self) }
            guard sum == 6 else { throw ExperimentError.invalid("MLX GPU arithmetic check failed") }
            let data = try JSONSerialization.data(withJSONObject: [
                "status": "runtime-probe-only; no model inference",
                "device": MTLCreateSystemDefaultDevice()?.name ?? "unavailable",
                "memory": memory(), "sum_check": sum,
            ], options: [.prettyPrinted, .sortedKeys])
            FileHandle.standardOutput.write(data)
            return
        }
        guard args.count == 3 else {
            throw ExperimentError.invalid("Usage: gfx004 MODEL.dlssmodel FIXTURES_DIR NEW_OUTPUT_DIR | --probe")
        }
        let modelURL = URL(fileURLWithPath: args[0], isDirectory: true)
        let inputsURL = URL(fileURLWithPath: args[1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[2], isDirectory: true)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: outputURL.path) else {
            throw ExperimentError.invalid("Output directory already exists; preserve earlier runs")
        }
        let manifestData = try Data(contentsOf: modelURL.appendingPathComponent("manifest.json"))
        guard let manifest = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              let architecture = manifest["architecture"] as? String,
              ["mlxdlss.neural-rendering-transformer.v1", "nrk.neural-rendering-transformer.v1"].contains(architecture)
        else { throw ExperimentError.invalid("A real neural-rendering transformer package is required; no mock/affine fallback") }
        try fm.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var report: [String: Any] = [
            "status": "running", "backend": "MLX/Metal", "execution": "metal-fused", "precision": "float16",
            "profile": "standard", "intensity": 1, "noise_frame_index": 0,
            "processing_scale": 1, "detail_strength": 1, "colour_strength": 1,
            "input_output_size": [512, 320], "network_size": [512, 320],
            "colour_contract": "SDR gamma-encoded sRGB RGB float32 [0,1]; PNG output quantized to 8-bit",
            "temporal_history": false, "super_resolution": false, "frame_generation": false,
            "timing_method": "DispatchTime monotonic wall clock; await render returns materialized host RGB; head timing uses MLX eval(output)",
            "load_note": "Constructor/validation time; lazy evaluation or JIT can be charged to first frame; not OS cold-cache time",
            "warmup_count": 2, "warm_sample_count": 10, "before_load_memory": memory(),
        ]
        let loadStart = now()
        let head = try MLXNeuralRenderer(packageURL: modelURL, executionMode: .metalFused, computePrecision: .float16)
        report["model_constructor_ms"] = milliseconds(loadStart)
        report["after_load_memory"] = memory()
        let backend = NeuralRenderingFirstFrameBackend(head: head, configuration: .init(profile: .standard))
        var cases: [[String: Any]] = []
        for (index, name) in ["interior", "exterior", "avatar"].enumerated() {
            let source = try readImage(inputsURL.appendingPathComponent("\(name).png"))
            let request = try NeuralRenderRequest(sequenceID: UInt64(index + 1), inputs: [source])
            var last: HostTensor?
            let firstStart = now()
            let first = try await backend.render(request)
            let firstMS = milliseconds(firstStart)
            guard first.output(named: "color") != nil else { throw ExperimentError.invalid("No first-frame output") }
            for _ in 0..<2 { _ = try await backend.render(request) }
            var samples: [Double] = [], headSamples: [Double] = []
            for _ in 0..<10 {
                let start = now()
                let result = try await backend.render(request)
                samples.append(milliseconds(start))
                headSamples.append(Double(result.timing.executionNanoseconds) / 1_000_000)
                last = result.output(named: "color")
            }
            guard let output = last, let firstOutput = first.output(named: "color") else {
                throw ExperimentError.invalid("No warm model output")
            }
            try writeImage(output, to: outputURL.appendingPathComponent("\(name).png"))
            // Preserve a second actual inference for the deterministic-still control.
            try writeImage(firstOutput, to: outputURL.appendingPathComponent("\(name)-first.png"))
            var bypassConfiguration = NeuralRenderingFirstFrameConfiguration(profile: .standard)
            bypassConfiguration.intensity = 0
            let bypass = NeuralRenderingFirstFrameBackend(head: head, configuration: bypassConfiguration)
            guard let bypassOutput = try await bypass.render(request).output(named: "color") else {
                throw ExperimentError.invalid("No bypass output")
            }
            try writeImage(bypassOutput, to: outputURL.appendingPathComponent("\(name)-bypass.png"))
            cases.append([
                "name": name, "first_call_in_case_ms": firstMS,
                "first_model_frame": index == 0, "warm_pipeline_ms": samples,
                "warm_head_eval_ms": headSamples, "after_case_memory": memory(),
            ])
            report["cases"] = cases
            try writeJSON(report, to: outputURL.appendingPathComponent("timings.json"))
        }
        report["status"] = "completed-real-model-inference"
        report["final_memory"] = memory()
        try writeJSON(report, to: outputURL.appendingPathComponent("timings.json"))
    }
}
