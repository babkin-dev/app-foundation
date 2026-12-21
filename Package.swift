// swift-tools-version: 6.0
import PackageDescription

let modules = ["AppRuntime", "AppUpdateKit", "DiagnosticsKit", "WorkerKit"]
let package = Package(
    name: "AppFoundation",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: modules.map { .library(name: $0, targets: [$0]) },
    targets: modules.flatMap { name -> [Target] in
        [.target(name: name),
         .testTarget(name: name + "Tests", dependencies: [.target(name: name)])]
    }
)
