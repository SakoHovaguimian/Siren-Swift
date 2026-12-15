// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SirenSwift",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "siren", targets: ["Siren"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "604.0.0")
    ],
    targets: [
        .executableTarget(
            name: "Siren",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftParserDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax")
            ],
            resources: [.copy("Resources")]
        )
    ]
)
