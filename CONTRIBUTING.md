# Contributing to NetScope

Thanks for taking the time to contribute. This document covers the development setup, the
conventions the codebase follows, and what a pull request needs to contain.

## Before you start

- **Bug reports and feature requests:** open an issue using the templates. Reproducible steps,
  macOS version, Mac model and network type (Wi-Fi/Ethernet/VPN) make the difference.
- **Security problems:** do not open an issue. Follow [SECURITY.md](SECURITY.md).
- **Large changes:** open an issue first so the design can be discussed before you write code.
  Discovery and naming heuristics are the areas where a "small fix" most often needs a design
  decision.

## Requirements

| Tool | Version |
|---|---|
| macOS | 15 (Sequoia) or later |
| Xcode | 16 or later (Swift 6 toolchain) |
| Swift | 6.0 or later |

No package manager, no third-party dependencies. `git clone` and `swift build` is the whole
setup.

## Development workflow

```sh
git clone git@github.com:zopyx/mac-lanscan.git
cd mac-lanscan

swift build                 # debug build of library + app
swift test                  # unit tests, network tests skip when CI=1
make app                    # release build, signed .app in build/
make run                    # build and launch
scripts/snapshot.sh         # render the UI to build/snapshots/*.png
```

The package has three targets:

- `NetScopeKit` — all domain logic, no SwiftUI. This is where scan, naming, vendor, port,
  persistence and export code lives, and where tests belong.
- `NetScope` — the SwiftUI app: state, window, table, inspector, sheets.
- `NetScopeKitTests` — unit tests; integration tests against the local network are skipped
  when `CI=1`.

Run a single test:

```sh
swift test --filter SearchQueryTests
```

## Conventions

**Swift**

- Swift 6 language mode, strict concurrency. Shared mutable state lives in an `actor`;
  UI state lives in a `@MainActor @Observable` model.
- Library code must be `Sendable`-clean and must not touch AppKit or SwiftUI.
- No force unwraps on anything that came from the network, a file or a process. Return `nil`
  or throw `ScanError` instead.
- Prefer small files with one responsibility, matching the existing module names.
- No new dependencies. If a capability is missing, implement it or open an issue explaining why
  a dependency is unavoidable.

**Network code**

- Everything runs unprivileged. Do not add code that requires root, a privileged helper, raw
  sockets or a system extension.
- Never block the main thread. Discovery, ICMP, DNS, Bonjour and port scanning are all `async`.
- Always close sockets and reap child processes, including on cancellation and error paths.
- Respect timeouts: a scan of a /24 must finish in seconds, not minutes.

**UI**

- Follow `Sources/NetScope/Shared/Theme.swift`. No hard-coded colours, fonts or spacing values
  that duplicate a token there.
- Dark mode is the primary appearance; every change must also be checked in light mode.
- Every control gets a tooltip, a keyboard shortcut where one is conventional, and a sensible
  disabled state.

**Commits and pull requests**

- Conventional Commits (`feat:`, `fix:`, `perf:`, `docs:`, `refactor:`, `test:`, `chore:`).
  The subject in imperative mood, under 72 characters; the body explains *why*.
- One logical change per pull request. Reformat-only changes belong in their own commit.
- A pull request must include what changed, how it was verified (commands and their output),
  and any user-visible consequence. Screenshots for UI changes.
- Update `CHANGELOG.md` under `Unreleased` for user-visible changes.

## Pull request checklist

- [ ] `swift build` is clean (no new warnings).
- [ ] `swift test` passes locally.
- [ ] New logic has a test; bug fixes have a test that fails before the fix.
- [ ] No new dependency, no privilege escalation, no blocking work on the main thread.
- [ ] `CHANGELOG.md` updated for user-visible changes.
- [ ] UI changes verified in dark and light appearance, screenshot attached.
- [ ] No unrelated formatting churn.

## Releasing

Releases are cut from `main` by a maintainer:

1. Move `Unreleased` entries in `CHANGELOG.md` under the new version and date it.
2. `git tag -a v1.0.0 -m "NetScope 1.0.0"` and push the tag.
3. `make dmg` and attach `build/NetScope-1.0.0.dmg` plus its SHA-256 to the GitHub release.

The bundle is ad-hoc signed, not notarised. Note that in the release text so users know about the
Gatekeeper prompt.

## License

By contributing you agree that your contribution is licensed under the MIT License
(see [LICENSE](LICENSE)).
