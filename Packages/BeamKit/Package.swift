// swift-tools-version: 5.9
import PackageDescription

// A copy of Border Beam's iOS package (MIT, Jakub Antalik, https://github.com/Jakubantalik/Libraries.dev), kept here only so
// the beam can be frozen in place when a button is tapped: `beamFrozenTime` is public in this copy.
let package = Package(
    name: "BeamKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BeamKit", targets: ["BeamKit"])],
    targets: [
        .target(
            name: "BeamKit",
            resources: [
                .copy("Resources/beam-spec.json"),
                .process("BeamShaders.metal"),
            ]
        ),
    ]
)
