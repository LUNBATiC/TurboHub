// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NodeMobileRuntime",
    platforms: [
        .iOS(.v17),
        .tvOS(.v17)
    ],
    products: [
        .library(name: "NodeMobileRuntime", targets: ["NodeMobileRuntime"])
    ],
    targets: [
        // Prebuilt Node.js 26 LTS for iPhone, iPad and Apple TV (no JIT), from jo32/nodejs-mobile.
        // Pinned by URL + SHA-256 so every build resolves the same runtime.
        .binaryTarget(
            name: "NodeMobile",
            url: "https://github.com/jo32/nodejs-mobile/releases/download/v26.13.0-tvbox.2/nodejs-mobile-v26.13.0-apple.zip",
            checksum: "1cefe7a6d9ab7216236b733456e70067a488e0d2cc80e37aa85c56a7f9b0d667"
        ),
        .target(
            name: "NodeMobileRuntime",
            dependencies: ["NodeMobile"],
            path: "Sources/NodeMobileRuntime"
        )
    ]
)
