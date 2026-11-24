// swift-tools-version: 5.9
import PackageDescription

// transcribe.cpp 0.4.2 (MIT, by the Handy project): the open speech-to-text engine behind Handy. The Swift wrapper in Sources is copied
// unchanged from bindings/swift at the v0.4.2 tag. The native engine is the project's own prebuilt xcframework (Metal on Apple silicon),
// pinned here by its SHA-256, so SwiftPM refuses it if the file ever changes.
let package = Package(
    name: "TranscribeCpp",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "TranscribeCpp", targets: ["TranscribeCpp"])],
    targets: [
        .binaryTarget(
            name: "CTranscribe",
            // The project's own zip with the folder renamed to match this target (Swift Package Manager requires it), served from
            // asitkhanda/nativity-macos-releases because the build tools refuse the original name.
            url: "https://github.com/asitkhanda/nativity-macos-releases/releases/download/deps-2026-11/CTranscribe-0.4.2.xcframework.zip",
            checksum: "8c12f0bbe3a3fecadfa5ca913820832f716345719be10741fc658752107f5a38"
        ),
        .target(
            name: "TranscribeCpp",
            dependencies: ["CTranscribe"],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Foundation"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
            ]
        ),
    ]
)
