// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "GlowOrbit",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .iOSApplication(
            name: "GlowOrbit",
            targets: ["AppModule"],
            bundleIdentifier: "com.aakisachi.glow-orbit",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.purple),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
