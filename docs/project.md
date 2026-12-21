---
area: personal
client: personal
purpose: Share scheduling, diagnostics, update policy and worker compatibility across independent Swift applications.
work_here: [Swift libraries, tests, package releases]
not_here: [App configuration, deployment credentials]
---
# AppFoundation

Each library is a SwiftPM product with its own tests. The scheduler, diagnostic reporter and updater started as separate packages. Coordinating changes across three repositories added review overhead, so the sources were consolidated without coupling their dependencies. The originals retain their private histories. WorkerKit starts with eligibility checks. A controller cannot guarantee that a worker will still be idle when the package arrives.
