# Contribute to AppFoundation

Open an issue with a concrete example. What did you try, what happened and what did you expect? Include the Swift and OS versions. Use synthetic data in screenshots, tests and logs.

Include the failing test, the observed behavior and what changes for callers. Exercise offline, cancellation and recovery paths when relevant. Use temporary test keys. Keep unrelated modules independent.

Start a short branch and make one focused change. Run these commands from the repository root on a Mac.

```sh
swift test
python3 scripts/catalog.py --check
```

Run `python3 scripts/catalog.py` after changing public declarations. Include the updated index and describe any compatibility implications in the pull request. Add a short entry under Unreleased in CHANGELOG.md.

Only submit work you can share under the [MIT license](LICENSE). Use [private reporting](SECURITY.md) for security issues.
