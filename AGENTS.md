# AppFoundation

Read [the project guide](docs/README.md). Run `swift test` from the package root.
Keep each library independently importable. Keep application data, keys and addresses out of tests and diagnostics.

## What belongs in the package

| Module | Reusable behavior | Host responsibility |
|---|---|---|
| `AppRuntime` | Scheduling, backoff, power and connectivity signals | Workload, polling intervals and exceptions |
| `AppUpdateKit` | Version comparison, update state and backup mechanics | Feed, trust configuration, install timing and backup location |
| `DiagnosticsKit` | Counters and report formatting | Allowed fields, redaction policy, retention and destinations |
| `WorkerKit` | Generic compatibility checks, transfer and archive verification | Pairing, endpoint selection, job semantics and activation policy |

Could an unrelated app use the API unchanged and test it with invented inputs? Check defaults, enum cases, errors, log fields and examples for hidden policy. A sequence of generic callbacks that reproduces a specific workflow belongs in the host. A retry mechanism may accept a delay. The host decides which operations are safe to retry. Keep that decision and its tests in the host.

Dependencies point from host to library. Never import a consuming app or hard-code its identity, preference keys or private endpoints, even behind a wrapper.

Keep safety checks in the library. Limit diagnostic reports to explicitly allowed fields and events. Reject unverified archives before staging or delivery. Never ship signing material.

## Public contributions

- Every push is public, including the first push of a branch. Write tests and examples from scratch with invented data. Never copy a host’s files, fixtures, history or agent instructions.
- Exclude real records, identifying details, activity traces, machine paths, credentials, keys and private links. Review the outgoing commits, filenames, branch and tag names, issue and PR text, CI output and release attachments. Inspect rendered examples and strip image metadata before sharing.
- If unsure, hold the change and ask the maintainer privately without quoting sensitive values. On suspected exposure, stop publication and arrange credential rotation where needed. Deleting a file leaves its history visible.

Use a public Git identity with a no-reply email. Send changes through a pull request for maintainer review. Keep this guide canonical. CLAUDE.md links to it.
