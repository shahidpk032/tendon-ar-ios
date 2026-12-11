# Tendon AR for iPhone / iPad: build steps (version 1.6.1, build 1)

Native SwiftUI + ARKit/SceneKit port of the Android app `com.ironaxis.tendonar` 1.6.1 (versionCode 8).
Bundle ID `com.ironaxis.tendonar`, Team J35LR8WZ6W. iPhone portrait; iPad all orientations (side-by-side in landscape).

> Nothing is uploaded or submitted to Apple without Mohamed's go-ahead. The App Store Connect app record does not exist yet.

## Not in the repo or the source zip (on purpose)
- `Config/Local.xcconfig` (optional local overrides; template in `Config/`).
- Any `.p8` / `.p12` / `.mobileprovision` / certificate, and the generated `.xcodeproj`.

## Apple setup (done through the App Store Connect API)
- Bundle ID `com.ironaxis.tendonar` registered (no extra capabilities; ARKit needs none).
- Provisioning profile **"TendonAR AppStore"** (IOS_APP_STORE) using the existing certificate
  "Apple Distribution: Mohamed Shahid" (expires Dec 2027).

## Route A: GitHub Actions (manual only)
Private repo `https://github.com/shahidpk032/tendon-ar-ios`, workflow `.github/workflows/testflight.yml` ("iOS build", macOS runner).
Encrypted secrets: `ASC_KEY_P8_B64`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `DIST_CERT_P12_B64`, `DIST_CERT_P12_PASSWORD`, `PROFILE_B64`.
- `check`: XcodeGen, unsigned compile for iOS + unit tests on a simulator. No signing, no upload, **no App Store Connect app record needed**.
- `release` + build number: archive (Release signed manually with "Apple Distribution" + "TendonAR AppStore"),
  export with destination `upload` = TestFlight. **Needs the App Store Connect app record first.**
- macOS minutes count 10x on the free private plan; batch fixes before re-running.

## Route B: on a Mac (Xcode 16+)
1. `brew install xcodegen && xcodegen generate`
2. Open `TendonAR.xcodeproj`; SPM fetches GoogleMobileAds 13.x and UMP 3.x. Debug signs automatically with team J35LR8WZ6W.
3. AR needs a real device (no AR in the simulator).

## AdMob (iOS)
- `Config/Base.xcconfig` holds the only two IDs: `ADMOB_APP_ID` and `ADMOB_BANNER_UNIT_ID`. They are Google's TEST IDs now.
- Before release: create the iOS app + an anchored adaptive banner unit in AdMob (pub-7031239607366443), put the real IDs there,
  and set the halal blocking (gambling, alcohol, dating, sexual/suggestive, interest-based lending, other sensitive categories).
- Banner only on the Plan overlay tab, in a fixed-height slot; none on Drawings (home) and none on the AR camera. UMP consent first.
- No ATT prompt (ads are non-personalised for IDFA); add `NSUserTrackingUsageDescription` + ATT only if that changes.
- App Privacy answers must include the AdMob SDK data (device ID / advertising data / diagnostics, per Google's guidance).

## Tests
- `TendonARTests/DxfTests.swift` (20 tests ported from the Android unit tests, incl. three real RAM Concept exports).
- Linux check: `cd linuxcheck && swift test` (Foundation-only core is symlinked in).
