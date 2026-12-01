// swift-tools-version: 6.2
import PackageDescription

// Copied to .scratch/gfx-004/runtime by experiment.py; all build products stay there.
let package = Package(
    name: "GFX004",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../vendor/MLX-DLSS"),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.0"),
    ],
    targets: [
        .executableTarget(
            name: "gfx004",
            dependencies: [
                .product(name: "DLSSCore", package: "MLX-DLSS"),
                .product(name: "DLSSMLX", package: "MLX-DLSS"),
                .product(name: "MLX", package: "mlx-swift"),
            ],
            path: "Sources"
        ),
    ]
)
