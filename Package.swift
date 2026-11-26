// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipVault",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ClipVaultCore",
            targets: ["ClipVaultCore"]
        ),
        .executable(
            name: "ClipVaultApp",
            targets: ["ClipVaultApp"]
        )
    ],
    targets: [
        .target(
            name: "ClipVaultCore",
            path: "Sources/ClipVaultCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AppKit"),
                .linkedFramework("Vision"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ImageIO"),
                .linkedFramework("CryptoKit")
            ]
        ),
        .executableTarget(
            name: "ClipVaultApp",
            dependencies: ["ClipVaultCore"],
            path: "Sources/ClipVaultApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "ClipVaultCoreTests",
            dependencies: ["ClipVaultCore"],
            path: "Tests/ClipVaultCoreTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
