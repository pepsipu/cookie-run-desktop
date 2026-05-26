// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CookieDesktop",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CookieDesktop", targets: ["CookieDesktop"])
    ],
    targets: [
        .target(
            name: "SpineC",
            path: "ThirdParty/spine-c",
            exclude: ["LICENSE"],
            sources: ["src"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("include")]
        ),
        .target(
            name: "SpineBridge",
            dependencies: ["SpineC"],
            path: "Sources/SpineBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "CookieDesktop",
            dependencies: ["SpineBridge"],
            resources: [
                .process("Resources/MenuBarIconTemplate.png"),
                .copy("Resources/RuntimeAssets"),
            ]
        ),
        .testTarget(name: "CookieDesktopTests", dependencies: ["CookieDesktop"])
    ]
)
