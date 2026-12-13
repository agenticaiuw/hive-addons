// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac-screen-recorder-audio",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "hive-record", targets: ["hive-record"]),
    ],
    targets: [
        .executableTarget(
            name: "hive-record",
            path: "Sources",
            sources: ["hive-record.swift"],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
            ]
        ),
    ]
)
