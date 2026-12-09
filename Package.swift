// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AGYSpark",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AGYSpark", targets: ["AGYSpark"])
    ],
    targets: [
        .executableTarget(
            name: "AGYSpark",
            path: "Sources/AgyDesk",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Combine"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
