# iPhone and iPad App (in progress)

This is the iOS counterpart to the Android shell under `mobile/android`. It
reuses the same React/TypeScript Web application; the native shell owns
session lifecycle, system permissions and (later) the capture companion.

## Status

**Milestone M1 — WebView shell skeleton.**

- `Piik.xcodeproj` builds an unsigned `Piik.app` for the iOS Simulator and
  generic iOS device.
- `WebViewController` hosts the shared Web app in a `WKWebView`: navigation
  history, reload, media-capture permission hand-off, external scheme
  handling and failure alerts.
- `PiikRuntime` is a placeholder facade mirroring the Android `NativeRuntime`
  surface (`start` / `stop` / `entryURL`). Until the Rust bridge lands it
  falls back to the public online channel.

Not implemented yet:

- Local Rust runtime bridged into the app (M2).
- Site approval / exact-origin trust protocol against the loopback entry (M3).
- ScreenCaptureKit capture and VideoToolbox H.264 encoding (M4).
- Remote control: iOS public APIs do not allow third-party touch/keyboard
  injection, so this platform will never match the Android remote-control
  feature. Native source audio is deferred.

## Milestones

| Milestone | Scope |
| --- | --- |
| M1 | Xcode project, `WKWebView` shell, CI unsigned builds |
| M2 | Rust iOS xcframework + C ABI facade (`crates/ios`) |
| M3 | Loopback entry, site approval, diagnostics wired to the Web shell |
| M4 | ScreenCaptureKit capture + VideoToolbox encoder feeding the native pipeline |
| M5 | Signing / IPA packaging recipe and side-load notes |

## Build with the Apple SDK

The iOS build requires macOS and the Apple SDK. Local Linux checkouts cannot
compile Swift or link Apple frameworks; compilation runs in the
`iOS build` GitHub Actions workflow on a hosted macOS runner, which uploads
unsigned development `.app` bundles.

To build locally on a Mac:

```sh
xcodebuild -project mobile/ios/Piik.xcodeproj -scheme Piik \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

For a real device, select a development team, bundle identifier and
provisioning profile in Xcode; the committed project ships with no signing
identity.

## Boundary notes

- The shell keeps one admitted runtime per process; waking the App via a
  `piik://` URL never approves a site or confirms capture consent.
- Camera and microphone requests retain the requesting web origin, matching
  the Android permission-owner boundary.
- Simulator builds have no ScreenCaptureKit; real-device capture is verified
  on device only.
