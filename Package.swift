// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SpikDoum",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "SpikDoum", targets: ["SpikDoum"])],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4", traits: [])
    ],
    targets: [
        .target(
            name: "ObjCExceptionCatcher",
            path: "Sources/ObjCExceptionCatcher",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "SpikDoum",
            dependencies: [
                "ObjCExceptionCatcher",
                .product(name: "FluidAudio", package: "FluidAudio")
            ]
        ),
        .testTarget(name: "SpikDoumTests", dependencies: ["SpikDoum", "ObjCExceptionCatcher"])
    ],
    swiftLanguageModes: [.v5]
)
