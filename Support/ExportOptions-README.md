# Shipping NetScope

This package builds a **SwiftPM executable**, not an Xcode archive. That shapes how
distribution works: `scripts/build-app.sh` produces a complete `.app` and signs it
ad-hoc, and `scripts/make-dmg.sh` wraps that `.app` in a disk image. No Xcode
project, no `xcodebuild -exportArchive`, no `ExportOptions.plist` is involved in
the local workflow. Keep this file next to `Support/` so nobody goes looking for
an export step that does not exist.

## What the toolchain produces

| Command | Result | Signature |
|---|---|---|
| `scripts/build-app.sh` | `build/NetScope.app` | ad-hoc (`-`) |
| `scripts/make-dmg.sh` | `build/NetScope-1.0.0.dmg` + `.sha256` | ad-hoc, inside the image |

The bundle is `de.zopyx.netscope`, minimum macOS 15.0, signed with
`codesign --force --deep --sign - --entitlements Support/NetScope.entitlements`.
`codesign --verify --deep --strict` passes locally, but **Gatekeeper will still
quarantine the DMG on another Mac** because ad-hoc signatures carry no Team ID and
the app is not notarised. That is expected; see below.

## Local use (no Developer ID)

Users who download the DMG must remove the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/NetScope.app
```

or right-click → Open the first time. `app-sandbox` is `false`, so the app runs
from `/Applications` without container paths, and the extended-attribute strip in
`build-app.sh` (`xattr -cr`) keeps codesign from choking on Finder metadata.

## Real distribution: Developer ID + notarisation

You need an Apple Developer Program membership and a *Developer ID Application*
certificate in the login keychain.

1. **Sign with a real identity.** Override the ad-hoc signature:

   ```sh
   codesign --force --deep --options runtime --timestamp \
            --sign "Developer ID Application: Your Name (TEAMID)" \
            --entitlements Support/NetScope.entitlements \
            build/NetScope.app
   ```

   `--options runtime` (hardened runtime) is mandatory for notarisation. NetScope
   needs no `com.apple.security.cs.*` exceptions: it is a plain AppKit/SwiftUI
   app with no JIT, no unsigned dylibs, no scripting bridge.

2. **Store credentials once:**

   ```sh
   xcrun notarytool store-credentials "netscope-notary" \
       --apple-id "you@example.com" --team-id TEAMID \
       --password "app-specific-password"
   ```

3. **Notarise and staple the DMG** (stapling the image is what users actually
   download; staple the `.app` too if you ship it outside an image):

   ```sh
   xcrun notarytool submit build/NetScope-1.0.0.dmg \
       --keychain-profile "netscope-notary" --wait
   xcrun stapler staple build/NetScope-1.0.0.dmg
   xcrun stapler validate build/NetScope-1.0.0.dmg
   spctl -a -vvv -t open --context context:primary-signature build/NetScope-1.0.0.dmg
   ```

   `notarytool submit` usually takes 1–5 minutes. `spctl` prints
   `source=Notarized Developer ID` on success.

4. **Re-create the checksum** after stapling, because stapling rewrites the image:

   ```sh
   shasum -a 256 build/NetScope-1.0.0.dmg > build/NetScope-1.0.0.dmg.sha256
   ```

## Mac App Store

The App Store build cannot be produced from this package as-is: the store
requires a sandboxed app inside an `.xcarchive`, submitted with Xcode or
`xcrun altool`/`notarytool`-independent upload. Two blockers are structural:

* `com.apple.security.app-sandbox` is `false` on purpose (raw ICMP, ARP/NDP and
  Bonjour browsing behave differently in a container).
* SwiftPM emits no `.xcarchive`; you would need an Xcode project or an
  `xcodebuild -project` wrapper that consumes the same sources.

If a store build is ever required, add an Xcode target that compiles the same
`Sources/` and a second entitlements file with `app-sandbox` set to `true`, then
verify that scanning still works — it likely needs
`com.apple.security.network.client`/`server` plus the local-network usage strings
that `Support/Info.plist` already contains.

## `ExportOptions.plist` (only if you later add an Xcode project)

`ExportOptions.plist` is an input to `xcodebuild -exportArchive`, which takes an
`.xcarchive`. It is not read by `codesign`, `hdiutil` or any script here. If an
Xcode project is added later, this template is the right starting point for
Developer ID distribution:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>                    <string>developer-id</string>
    <key>signingStyle</key>              <string>automatic</string>
    <key>teamID</key>                    <string>TEAMID</string>
    <key>destination</key>               <string>export</string>
    <key>signingCertificate</key>        <string>Developer ID Application</string>
    <key>hardenedRuntime</key>           <true/>
    <key>stripSwiftSymbols</key>         <true/>
    <key>manageAppVersionAndBuildNumber</key> <false/>
    <key>provisioningProfiles</key>
    <dict/>
</dict>
</plist>
```

`method` values by channel: `developer-id` (direct download), `app-store-connect`
(store), `mac-application` (local). For the store, `provisioningProfiles` must map
`de.zopyx.netscope` to the matching profile.

## Checklist before publishing

- [ ] `make test` green on a clean checkout
- [ ] `scripts/build-app.sh` → `codesign --verify --deep --strict` passes
- [ ] `scripts/make-dmg.sh` → mount shows `NetScope.app` + `Applications` symlink
- [ ] `.dmg.sha256` regenerated after stapling
- [ ] On a machine that never built it: `spctl -a -vv /Applications/NetScope.app`
      prints `accepted … source=Notarized Developer ID`
- [ ] First launch shows the local-network permission prompt (the
      `NSLocalNetworkUsageDescription` string) — a silent scan failure means the
      prompt was denied in System Settings → Privacy & Security → Local Network
