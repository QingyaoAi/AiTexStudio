// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AiTexStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AiTexStudioCore", targets: ["AiTexStudioCore"]),
        .executable(name: "AiTexStudio", targets: ["AiTexStudio"])
    ],
    targets: [
        .target(
            name: "CSyncTeX",
            path: "Sources/CSyncTeX",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-O3", "-Wno-everything"])
            ],
            linkerSettings: [
                .linkedLibrary("z")
            ]
        ),
        .target(
            name: "AiTexStudioCore",
            dependencies: ["CSyncTeX"],
            path: "Sources/AiTexStudioCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("JavaScriptCore")
            ]
        ),
        .executableTarget(
            name: "AiTexStudio",
            dependencies: ["AiTexStudioCore"],
            path: "Sources/AiTexStudio",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("PDFKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("JavaScriptCore"),
                .linkedFramework("Security"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "AiTexStudioTests",
            dependencies: ["AiTexStudioCore"],
            path: "Tests/AiTexStudioTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
