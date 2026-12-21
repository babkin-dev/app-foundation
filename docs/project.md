---
area: personal
purpose: Independent Swift packages for scheduling, updates, worker protocols and diagnostics.
---
# AppFoundation

Each library is a SwiftPM product with its own tests. The scheduler, diagnostic reporter and updater started as separate packages. Coordinating changes across three repositories added review overhead, so the sources were consolidated without coupling their dependencies. WorkerKit checks eligibility and verifies packages before transport and staging. A controller cannot guarantee that a worker will still be idle when the package arrives.

## Worker delivery

The signing job runs `python3 scripts/sign-worker.py product 1.0.0 archive.zip product.worker --tool /path/to/sign_update` with `WORKER_SIGNING_KEY_FILE` set in the signing environment. Use a trusted release runner. Distribute only its corresponding public key with the receiving application.

Four big-endian bytes encode the JSON manifest length. A 64-byte Ed25519 signature over those exact JSON bytes precedes the manifest and the archive. The manifest binds the product, architecture, protocol, version, build and SHA-256 digest. The receiving service must authenticate the sender, bound the input and independently construct a WorkerPackage from immutable data. Verify the installed build and recheck activity immediately before activation. Retain a known working copy until the service passes its health check. A 202 response means the receiver accepted the upload.
