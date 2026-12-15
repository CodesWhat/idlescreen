// swift-tools-version: 6.0
//
// libFuzzer harnesses for the IdleScreenCore decoders. This package is not part
// of the app build. Build it with the swift.org open-source toolchain through
// ../scripts/run-fuzz.sh; Xcode's Swift cannot link -sanitize=fuzzer on macOS.
//
// Sources/IdleScreenCore is a symlink to the app's real Core sources, so the
// harnesses exercise the exact files the app ships.

import PackageDescription

let decoderTargets = [
  "Configuration",
  "LegacyConfiguration",
  "AgentInbox",
  "AgentSignal",
  "AgentIntegration",
  "Camera",
  "Creative",
  "SavedLook",
  "PixelMaterials",
  "DisplayTopology",
  "Health",
]

let package = Package(
  name: "IdleScreenFuzz",
  platforms: [.macOS(.v15)],
  products: decoderTargets.map { .executable(name: "Fuzz\($0)", targets: ["Fuzz\($0)"]) },
  targets: [
    .target(name: "IdleScreenCore"),
    .target(name: "FuzzSupport", dependencies: ["IdleScreenCore"]),
  ]
    + decoderTargets.map {
      .executableTarget(
        name: "Fuzz\($0)",
        dependencies: ["IdleScreenCore", "FuzzSupport"]
      )
    }
)
