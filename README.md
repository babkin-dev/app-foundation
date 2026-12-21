# AppFoundation

Four independent Swift libraries for native apps. Select the products you need.
Swift 6, macOS 14 or iOS 17. No other repository or account is required.

| Import | Use |
|---|---|
| AppRuntime | Schedule work according to visibility, power and connectivity |
| AppUpdateKit | Coordinate update preferences, downloads and recovery |
| DiagnosticsKit | Collect local counters and prepare an on-demand report |
| WorkerKit | Decide whether a worker is eligible for an update |

## Quick start

Run `swift test` from this folder. To try a module in a neighboring package, add
`.package(path: "../app-foundation")` to its dependencies and
`.product(name: "WorkerKit", package: "app-foundation")` to the target.

```swift
import WorkerKit
let release = WorkerTarget(product: "example", platform: "mac", build: 5, protocols: 1...2)
let decision = release.decision(for: nil) // .offline until the first report
```

[Project guide](docs/README.md) · [Changes](CHANGELOG.md)
