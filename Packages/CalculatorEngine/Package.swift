// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "CalculatorEngine",
    defaultLocalization: "en",
    platforms: [.macOS("15.4")],
    products: [
        .library(name: "CalculatorEngine", targets: ["CalculatorEngine"])
    ],
    targets: [
        .target(name: "CalculatorEngine", resources: [.process("Resources")]),
        .testTarget(name: "CalculatorEngineTests", dependencies: ["CalculatorEngine"])
    ]
)
