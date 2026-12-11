import SwiftUI
import UIKit
import GoogleMobileAds
import UserMessagingPlatform

/// =============================================================================================
/// ADMOB IDS (iOS). The IDs live in ONE place: Config/Base.xcconfig (ADMOB_APP_ID, ADMOB_BANNER_UNIT_ID),
/// passed through Info.plist (GADApplicationIdentifier, TABannerUnitID).
/// They are the real iOS AdMob IDs (pub-7031239607366443). The googleTest constants below are only used to
/// report in the Info screen whether test IDs are configured.
/// Halal content filtering (block gambling, alcohol, dating, sexual/suggestive, interest-based lending, ...) is
/// set in the AdMob console. Banner on the Plan overlay tab only; no interstitials; never on the AR camera.
/// =============================================================================================
enum AdsConfig {
    static let googleTestAppID = "ca-app-pub-3940256099942544~1458002511"
    static let googleTestBannerID = "ca-app-pub-3940256099942544/2435281174"

    static var appID: String { Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String ?? "" }
    static var bannerUnitID: String { Bundle.main.object(forInfoDictionaryKey: "TABannerUnitID") as? String ?? "" }

    static func isPlaceholder(_ id: String) -> Bool {
        let u = id.uppercased()
        return id.isEmpty || u.contains("XXXX") || u.contains("YYYY") || u.contains("REPLACE") || u.contains("YOUR_") || u.contains("$(")
    }

    static var idsArePlaceholders: Bool { isPlaceholder(appID) || isPlaceholder(bannerUnitID) }
    static var usingTestIDs: Bool { appID == googleTestAppID || bannerUnitID == googleTestBannerID }

    static var stateText: String {
        if idsArePlaceholders { return "skipped (placeholder IDs)" }
        return usingTestIDs ? "test banner (plan screen only)" : "live banner (plan screen only)"
    }
}

/// UMP consent first, then the SDK. Failures never affect drawings, AR or PDF; the slot just stays empty.
final class AdsManager: ObservableObject {
    static let shared = AdsManager()
    @Published private(set) var ready = false
    private var started = false
    private var initialized = false

    func start() {
        if started { return }
        started = true
        if ScreenshotMode.on { return }
        if AdsConfig.idsArePlaceholders { return }
        let consent = ConsentInformation.shared
        if consent.canRequestAds { initialize() }
        consent.requestConsentInfoUpdate(with: RequestParameters()) { [weak self] _ in
            DispatchQueue.main.async {
                ConsentForm.loadAndPresentIfRequired(from: Dialogs.top()) { _ in
                    DispatchQueue.main.async { if ConsentInformation.shared.canRequestAds { self?.initialize() } }
                }
            }
        }
    }

    private func initialize() {
        if initialized { return }
        initialized = true
        MobileAds.shared.start { [weak self] _ in DispatchQueue.main.async { self?.ready = true } }
    }
}

/// Fixed-height slot (anchored adaptive banner height for this width), white like the Android slot.
struct BannerSlot: View {
    let width: CGFloat
    @ObservedObject private var ads = AdsManager.shared

    var body: some View {
        let size = currentOrientationAnchoredAdaptiveBanner(width: max(1, width))
        ZStack {
            Color.white
            if ads.ready {
                BannerContainer(adSize: size).frame(width: size.size.width, height: size.size.height)
            }
        }
        .frame(height: max(50, size.size.height))
        .frame(maxWidth: .infinity)
        .background(Color.white.ignoresSafeArea(edges: .bottom))
    }
}

private struct BannerContainer: UIViewRepresentable {
    let adSize: AdSize

    func makeUIView(context: Context) -> BannerView {
        let b = BannerView(adSize: adSize)
        b.adUnitID = AdsConfig.bannerUnitID
        b.rootViewController = Dialogs.top()
        b.load(Request())
        context.coordinator.width = adSize.size.width
        return b
    }

    func updateUIView(_ b: BannerView, context: Context) {
        if context.coordinator.width != adSize.size.width {
            context.coordinator.width = adSize.size.width
            b.adSize = adSize
            b.load(Request())
        }
    }

    func makeCoordinator() -> Coord { Coord() }
    final class Coord { var width: CGFloat = 0 }
}
