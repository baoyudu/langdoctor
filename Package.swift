// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LangDoctor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "LangDoctor",
            path: "Sources/LangDoctor",
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
