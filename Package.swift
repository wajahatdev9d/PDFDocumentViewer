// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "PDFViewerKit",
    platforms: [
        .iOS(.v16)
    ],
    products: [
        .library(name: "PDFViewerKit", targets: ["PDFViewerKit"])
    ],
    targets: [
        .target(
            name: "PDFViewerKit",
            dependencies: []
        )
    ]
)

