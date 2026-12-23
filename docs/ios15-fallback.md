# iOS 15 fallback (unofficial fork)

This branch (`ios15-fallback` in `syrr/condr-ios15`) backports the iOS Companion
(`mobile/ios`) from upstream's iOS 26 deployment target to **iOS 15.0**, packaged as an
ad-hoc signed IPA for TrollStore. It is not affiliated with or supported by the Condr
project. Base: `companion-v0.3.5` / `v0.3.5` (`de0f547d`), matching the desktop 0.3.5
build it pairs with. The Rust library (`crates/condr-mobile`, `condr-client`) and the
protocol are upstream's; only its deployment target changes.

## Identity

So it can sit beside an official install and never shares its data:

- Bundle ID `dev.condr.companion.ios15`, display name **Condr15**
- App group `group.dev.condr.companion.ios15` (paired-device list)
- Keychain service `dev.condr.companion.ios15` (device key seed)
- No development team; CI ad-hoc signs with a stand-in team prefix (`ABCDE12345`) and
  the entitlements above plus `aps-environment: development`. TrollStore preserves
  them on install.

Pairing is fresh: this build has its own device key, so pair it again from the
desktop's Settings › Pair device.

## How the downgrade is done

Most of it lives in one file, `mobile/ios/Condr/App/Compatibility.swift`, so upstream
sources stay close to the original and rebasing is mostly re-checking that file:

- **Observation → ObservableObject.** The seven `@Observable` models (`Session`,
  `Router`, `Preferences`, `Alerts`, `AppLock`, `Push`, `Pairing`) are
  `ObservableObject` with `@Published` stored properties; views use
  `@EnvironmentObject` instead of `@Environment(Type.self)`. `Push` is optional, so it
  rides a custom environment key. `@Bindable` is gone (EnvironmentObject's `$` covers
  it). One behavioural difference: views now re-render on any published change of an
  object they observe, not only the properties they read.
- **NavigationStack → NavigationView.** A shim `NavigationStack(path:)` wraps a stack
  `NavigationView`; `navigationDestination(for:)` renders one hidden link per path
  element, active while the element is in the path, so programmatic path changes (a
  banner opening a Pane, forgetting a Device) push/pop as upstream and the back button
  truncates the path. `NavigationLink(value:)` appends to the path; list/form rows opt
  into a disclosure chevron. No zoom transition.
- **Tab(value:) → tabItem/tag**, badge kept. No tab-bar minimize behaviour.
- **Liquid Glass → material.** `glassEffect` is `.ultraThinMaterial` in the shape with
  a hairline stroke and shadow; tint is honoured, interactivity is not.
  `.glassProminent` is `.borderedProminent`. `safeAreaBar` is `safeAreaInset`.
- **DataScanner → AVFoundation.** `Scanner.swift` drives `AVCaptureMetadataOutput`
  (QR only) with a preview layer; the reticle overlay is upstream's.
- **Edit menu → action sheet.** Terminal long-press Copy uses `UIAlertController`
  (no `UIEditMenuInteraction` before iOS 16).
- **TextField(axis:) → TextEditor** for the terminal draft (placeholder overlaid,
  editor background cleared via appearance proxy); the pairing link field is a plain
  single-line field.
- **Small shims:** two-parameter/initial/no-parameter `onChange`, `sensoryFeedback`
  (UIKit haptics), `ContentUnavailableView`, `LabeledContent`, `onGeometryChange`
  (preferences), `toolbarVisibility` (navigation bar via `navigationBarHidden`, tab
  bar via UIKit), `String(localized:)` / `LocalizedStringResource` (= `String`; only
  English ships), `Duration` + `Task.sleep(for:)`, `Mutex` (NSLock), asset symbols →
  asset name strings, `.smooth`/`.snappy`/`.spring(duration:bounce:)` → classic
  animations, shape shorthand (`.rect`/`.circle`/`.capsule`) → explicit shapes,
  `MagnifyGesture` → `MagnificationGesture`, `URL.appending(path:)` →
  `appendingPathComponent`.
- **No-ops (visual only):** `contentTransition`, `symbolEffect`,
  `presentationDetents` (sheet is full height), `scrollPosition`, `scrollDisabled`,
  `scrollIndicators`, `scrollBounceBehavior`, `contentMargins`,
  `matchedTransitionSource` / `navigationTransition`, `onScrollGeometryChange`
  (the score's edge fades and header fold stay at rest; its scrub caption assumes the
  row is unscrolled), `onScrollVisibilityChange` (reports visible).
- **Deployment targets:** `project.yml` iOS 15.0, CondrKit `platforms: [.iOS(.v15)]`,
  `script/build-mobile.sh` `IPHONEOS_DEPLOYMENT_TARGET=15.0`. SwiftTerm stays at
  upstream's pinned 1.99.0 — its package already declares iOS 14.

Face ID app lock, local-network prompt, notifications registration and the demo
scenes are upstream code and work as before, subject to the push note below.

## Known degradations

- **Push notifications** are unlikely to deliver: the IPA is ad-hoc signed with a
  development `aps-environment` and no provisioning profile, so APNs registration may
  fail or yield an unusable token. In-app banners still work while the app runs.
- Sheet detents, zoom navigation transitions, glass interactivity, scroll-driven
  score folding/edge fades, and the tab bar's scroll-minimize are absent (above).
- The terminal draft editor is a `TextEditor`: no auto-growing single-line look, and
  its height is capped with internal scrolling.
- Settings/Devices/Agents rows are buttons, not system navigation links: press
  highlight and VoiceOver traits differ slightly from upstream.

## Build and release

`.github/workflows/ios15-build.yml` (push to `ios15-fallback` or manual dispatch):
builds the Rust library in release, generates the Xcode project, archives unsigned,
ad-hoc signs with the entitlements above, verifies `MinimumOSVersion` and the
Mach-O `minos` are 15.0, and uploads `condr-companion-<version>-ios15.ipa` as an
artifact. Releases on this fork (`ios15-v<version>`, prerelease) attach that IPA;
install with TrollStore. CI green only proves it builds — device verification is
separate.

## Rebasing onto a newer upstream

1. Merge/rebase the new `companion-v*` tag; conflicts should concentrate in
   `Compatibility.swift`, `Scanner.swift`, `MainTabs.swift`, `project.yml` and the
   model files' property wrappers.
2. Grep `mobile/ios` for new post-iOS-15 APIs (the compiler with a 15.0 deployment
   target is the real check) and extend `Compatibility.swift` rather than rewriting
   call sites where a shim suffices.
3. Keep the bundle ID / app group / keychain service suffixes and the workflow's
   signing step; upstream's `companion.yml` must not run here (it needs the team's
   secrets and uploads to TestFlight).
4. Re-verify on a real iOS 15 device: install, scan/manual pairing, connect,
   terminal render + keyboard + key row, disconnect/reconnect, app lock.
