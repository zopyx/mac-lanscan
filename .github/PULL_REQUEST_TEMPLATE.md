## What changed

<!-- One paragraph. What behaviour is different after this PR? -->

## Why

<!-- The problem this solves. Link the issue: Closes #123 -->

## How it was verified

<!-- Commands and their actual output, not "tested locally". -->

```sh
swift build
swift test
```

## Screenshots

<!-- For UI changes: dark and light, rendered with scripts/snapshot.sh -->

## Checklist

- [ ] `swift build` is clean, `swift test` passes
- [ ] New logic is covered by a test; bug fixes have a regression test
- [ ] No new dependency, no root/privilege requirement, no blocking work on the main thread
- [ ] `CHANGELOG.md` updated under `Unreleased` for user-visible changes
- [ ] Verified in dark and light appearance (UI changes)
