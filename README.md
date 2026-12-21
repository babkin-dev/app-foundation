# AppFoundation

A Swift package for macOS and iOS apps that poll for data, check for releases, report local diagnostics or manage background workers. Import just the modules you use.

Swift 6 · macOS 14+ · iOS 17+ · [MIT](LICENSE)

[Browse Swift API](docs/catalog.md) · [JSON catalog](docs/catalog.json) · [Agent guide](llms.txt) · [Contribute](CONTRIBUTING.md)

| Import | Use |
|---|---|
| AppRuntime | Schedule work according to visibility, power and connectivity |
| AppUpdateKit | Coordinate update preferences, downloads and recovery |
| DiagnosticsKit | Collect local counters and prepare an on-demand report |
| WorkerKit | Check worker eligibility, verify a signed archive and deliver it to a paired endpoint |


## Install with Swift Package Manager

In Xcode, choose **File → Add Package Dependencies** and paste `https://github.com/babkin-dev/app-foundation.git`.
For a Swift package, add this dependency to `Package.swift`.

```swift
.package(url: "https://github.com/babkin-dev/app-foundation.git", exact: "0.1.0")
```

Add `.product(name: "AppRuntime", package: "app-foundation")` to your target’s dependencies.

## Quick start

A refresh loop can slow down after a failed request or when the system is conserving power.

```swift
import AppRuntime

let conditions = RuntimeConditions(online: true, conserving: true)
let nextDelay = conditions.delay(for: .seconds(15), failures: 1)
```

For worker delivery, add `.product(name: "WorkerKit", package: "app-foundation")`.
The controller can check whether a worker is ready before downloading an archive.

```swift
import WorkerKit

let release = WorkerTarget(product: "example", platform: "mac", build: 5, protocols: 1...2)
let decision = release.decision(for: nil) // .offline until the first report
```

[Worker delivery](docs/project.md#worker-delivery) covers signing, verification and the receiving service’s responsibilities.

[Documentation](docs/README.md) · [Changes](CHANGELOG.md) · [Security](SECURITY.md)
