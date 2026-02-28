// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PDFBucket",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "PDFBucket", targets: ["PDFBucketApp"])
    ],
    targets: [
        .executableTarget(
            name: "PDFBucketApp",
            path: "Sources/PDFBucketApp"
        )
    ]
)
