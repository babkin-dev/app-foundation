# Lessons

### A scheduler preference can outlive the updater that wrote it
`2026-12-20 · Mac update review and loopback tests`

Disabling Sparkle checks through its persistent preference also disabled them in a restored build.
At launch, a timer check could occupy the update session before the app requested its first check.
**Keep the owner’s choice on disk. Restrict the scheduler override to the running process and test relaunch.**
