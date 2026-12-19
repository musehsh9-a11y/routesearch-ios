import AppTrackingTransparency
import Foundation
import GoogleMobileAds
import SwiftUI
import UIKit
import UserMessagingPlatform

// MARK: - Ad IDs (single config point)

/// All AdMob IDs live here. Production IDs (the user's AdMob account,
/// registered 2026-12-19). Until the app is live on the App Store and linked
/// in AdMob, production units may return no fill — that is expected.
///
/// `appID` must match `GADApplicationIdentifier` in Info.plist (the SDK reads
/// the app ID from Info.plist only; this mirrors it for reference).
/// See SPEC.md "Ads (AdMob)".
enum AdsConfig {
    /// Production app ID — must match `GADApplicationIdentifier` in Info.plist.
    static let appID = "ca-app-pub-1068770674982885~8375843807"
    /// Banner unit (anchored adaptive). NOTE: only one unit ID was
    /// provided (2026-12-19), so banner and interstitial currently share
    /// it; whichever format it is not will simply return no fill until
    /// the second unit is created and set here.
    static let bannerUnitID = "ca-app-pub-1068770674982885/6561607016"
    /// Interstitial unit. See the note on `bannerUnitID`.
    static let interstitialUnitID = "ca-app-pub-1068770674982885/6561607016"

    /// True on TestFlight builds, detected from the App Store receipt
    /// (TestFlight receipts are named "sandboxReceipt"; App Store builds
    /// have a plain "receipt"). Local debug builds are sandbox too.
    static var isTestFlightBuild: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    /// Ads are fully disabled on TestFlight so store screenshots and
    /// hands-on testing stay clean (user request 2026-11-25). App Store
    /// builds serve ads normally.
    static var adsEnabled: Bool {
        !isTestFlightBuild
            && !ProcessInfo.processInfo.arguments.contains("-ScreenshotResult")
    }
}

// MARK: - Ads manager

/// Owns the whole ad lifecycle: UMP consent → ATT → SDK start, banner readiness,
/// and the frequency-capped interstitial.
///
/// Design rule: ads must never block or break the main UI. Every failure
/// (no network, consent error, no fill) is silent and simply results in no ad.
@MainActor
final class AdsManager: NSObject, ObservableObject {
    static let shared = AdsManager()

    /// True once consent + ATT have been handled and the SDK has started.
    /// The banner view observes this and only loads an ad afterwards.
    @Published private(set) var isReady = false

    private var didStart = false
    private var interstitial: InterstitialAd?
    private var isLoadingInterstitial = false

    private enum Key {
        static let resultCloseCount = "ads.resultCloseCount"
        static let interstitialPending = "ads.interstitialPending"
    }

    private override init() {
        super.init()
    }

    // MARK: Launch flow: UMP consent -> ATT -> start SDK

    /// Called once at launch (from ContentView). Safe to call again; it no-ops.
    func start() {
        guard AdsConfig.adsEnabled else { return }
        guard !didStart else { return }
        didStart = true

        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = false

        ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { [weak self] _ in
            // Even on error, UMP falls back to the previous session's consent
            // status; continue either way so ads never block the app.
            guard let self else { return }
            Task { @MainActor in
                if let viewController = Self.topViewController() {
                    ConsentForm.loadAndPresentIfRequired(from: viewController) { _ in
                        Task { @MainActor in self.requestATTAndStartSDK() }
                    }
                } else {
                    self.requestATTAndStartSDK()
                }
            }
        }
    }

    private func requestATTAndStartSDK() {
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            ATTrackingManager.requestTrackingAuthorization { [weak self] _ in
                Task { @MainActor in self?.startSDK() }
            }
        } else {
            startSDK()
        }
    }

    private func startSDK() {
        // If consent does not allow requesting ads (e.g. EEA user who has not
        // consented yet), stay silent: no SDK start, no ad loads this session.
        guard ConsentInformation.shared.canRequestAds else { return }
        MobileAds.shared.start(completionHandler: { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isReady = true
                self.loadInterstitial()
            }
        })
    }

    // MARK: Requests

    /// Builds an ad request. When ATT is not authorized, the user gets
    /// non-personalized ads only (npa=1), per Google's documented approach.
    /// nonisolated: only touches thread-safe APIs; also called from
    /// `UIViewRepresentable.makeUIView`, which is not actor-isolated.
    nonisolated static func makeRequest() -> Request {
        let request = Request()
        if ATTrackingManager.trackingAuthorizationStatus != .authorized {
            let extras = Extras()
            extras.additionalParameters = ["npa": "1"]
            request.register(extras)
        }
        return request
    }

    // MARK: Interstitial (frequency-capped)

    private func loadInterstitial() {
        guard isReady, interstitial == nil, !isLoadingInterstitial else { return }
        isLoadingInterstitial = true
        Task {
            do {
                let ad = try await InterstitialAd.load(
                    with: AdsConfig.interstitialUnitID,
                    request: Self.makeRequest()
                )
                ad.fullScreenContentDelegate = self
                interstitial = ad
            } catch {
                // Fail silently — no ad is better than a broken app.
            }
            isLoadingInterstitial = false
        }
    }

    /// Called every time the result screen closes (back button, edge
    /// flick, bottom-tab home, or dismissing the Map full-screen result).
    /// Shows an interstitial once per 5 closes. If no ad is loaded when
    /// one is due, the debt carries over to the next close.
    func noteResultClosed() {
        guard AdsConfig.adsEnabled else { return }
        let defaults = UserDefaults.standard
        var pending = defaults.bool(forKey: Key.interstitialPending)
        if !pending {
            let count = defaults.integer(forKey: Key.resultCloseCount) + 1
            if count >= 5 {
                defaults.set(0, forKey: Key.resultCloseCount)
                pending = true
                defaults.set(true, forKey: Key.interstitialPending)
            } else {
                defaults.set(count, forKey: Key.resultCloseCount)
            }
        }
        guard pending else { return }
        guard let interstitial else {
            loadInterstitial()
            return
        }
        // Let the pop / cover-dismiss animation finish first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.interstitial === interstitial,
                  let viewController = Self.topViewController() else { return }
            interstitial.present(from: viewController)
        }
    }

    // MARK: Helpers

    /// The topmost presented view controller of the active window scene, if any.
    /// nonisolated for the same reason as `makeRequest()`; every call site runs
    /// on the main thread in practice (app UI / SDK presentation).
    nonisolated static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

extension AdsManager: FullScreenContentDelegate {
    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        // The debt is settled only by an actual presentation.
        UserDefaults.standard.set(false, forKey: Key.interstitialPending)
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        interstitial = nil
        loadInterstitial() // preload the next one
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        interstitial = nil
        loadInterstitial()
    }
}

// MARK: - Banner (SwiftUI)

/// Anchored adaptive banner pinned above the bottom tab bar. Renders
/// nothing until the SDK is ready, and stays a blank strip if no ad
/// fills — it never blocks the UI.
struct AdBannerView: View {
    @ObservedObject private var ads = AdsManager.shared

    var body: some View {
        if AdsConfig.adsEnabled && ads.isReady {
            let width = Self.activeWindowWidth
            let adSize = currentOrientationAnchoredAdaptiveBanner(width: width)
            BannerContainer(adSize: adSize)
                .frame(maxWidth: .infinity)
                .frame(height: adSize.size.height)
                .background(Color(.systemBackground))
        }
    }

    private static var activeWindowWidth: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.screen.bounds.width ?? 375
    }
}

private struct BannerContainer: UIViewRepresentable {
    let adSize: AdSize

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = AdsConfig.bannerUnitID
        banner.rootViewController = AdsManager.topViewController()
        banner.delegate = context.coordinator
        banner.load(AdsManager.makeRequest())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, BannerViewDelegate {
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            // Fail silently: the banner area just stays blank.
        }
    }
}
