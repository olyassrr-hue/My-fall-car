// swift-tools-version:5.9
// SwiftPM manifest used only to run the pure-Swift logic tests on Linux/CI.
// The iOS app itself is generated from project.yml with XcodeGen.
import PackageDescription

let package = Package(
    name: "MyFallCarCore",
    targets: [
        .target(
            name: "MyFallCarCore",
            path: "MyFallCar",
            exclude: [
                "Data/daily_beater.json",
                "Data/project_car.json",
                "Data/parts_catalog.json",
                "Data/jobs.json"
            ],
            sources: [
                "Support",
                "Data",
                "CorePhysics",
                "GarageSystem",
                "Gameplay",
                "Track",
                "Persistence"
            ]
        ),
        .testTarget(
            name: "MyFallCarCoreTests",
            dependencies: ["MyFallCarCore"],
            path: "MyFallCar/Tests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
