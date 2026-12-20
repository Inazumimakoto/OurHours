// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "OurHoursCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(name: "OurHoursWidgetShared", targets: ["OurHoursWidgetShared"]),
        .library(
            name: "OurHoursCore",
            targets: ["OurHoursCore"]
        )
    ],
    targets: [
        .target(name: "OurHoursWidgetShared"),
        .target(
            name: "OurHoursCore",
            dependencies: ["OurHoursWidgetShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OurHoursCoreTests",
            dependencies: ["OurHoursCore", "OurHoursWidgetShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
