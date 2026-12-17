//
//  PaywallView.swift
//  QuickStudy
//

import StoreKit
import SwiftUI

struct PaywallView: View {
    /// Nil for entry points that aren't tracked, such as What's New.
    let surface: PaywallSurface?

    @Environment(StoreController.self) private var store
    @Environment(AnalyticsRecorder.self) private var analytics

    @State private var purchaseMessage: String?
    @State private var showPurchaseMessage = false

    var body: some View {
        // Presented as a sheet, the store view supplies its own close button.
        SubscriptionStoreView(productIDs: ProProduct.identifiers) {
            PaywallHeaderView(surface: surface)
        }
        .subscriptionStoreControlStyle(.compactPicker, placement: .bottomBar)
        .subscriptionStoreButtonLabel(.multiline)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .redeemCode)
        // Required by App Store Guideline 3.1.2 — SubscriptionStoreView renders
        // these as visible, tappable links itself once destinations are set.
        .subscriptionStorePolicyDestination(url: LegalLinks.termsOfUseURL, for: .termsOfService)
        .subscriptionStorePolicyDestination(url: LegalLinks.privacyPolicyURL, for: .privacyPolicy)
        .onInAppPurchaseStart { _ in
            analytics.record(.purchaseInitiated)
        }
        .onInAppPurchaseCompletion { _, result in
            switch result {
            case .success(.success):
                await store.refreshEntitlement()
                if !store.isPro {
                    present(String(localized: "The purchase went through but couldn't be verified. Try Restore Subscription."))
                }
            case .success(.pending):
                present(String(localized: "Your purchase needs approval before it can finish. You'll get Pro once it's approved."))
            case .success(.userCancelled):
                break
            case .failure(let error):
                present(error.localizedDescription)
            @unknown default:
                present(String(localized: "The purchase didn't complete. Try again."))
            }
        }
        // Restore and Redeem Code report no completion to this view; these fire when either
        // product's entitlement changes, so `paywallSheet` sees Pro turn on and closes the sheet.
        .currentEntitlementTask(for: ProProduct.monthly.rawValue) { _ in
            await store.refreshEntitlement()
        }
        .currentEntitlementTask(for: ProProduct.yearly.rawValue) { _ in
            await store.refreshEntitlement()
        }
        .background(BackgroundView())
        .onAppear {
            if let surface { analytics.record(.paywallShown(surface)) }
        }
        .onDisappear {
            if let surface, !store.isPro { analytics.record(.paywallDismissed(surface)) }
            Task { await store.refreshEntitlement() }
        }
        .alert("Purchase didn't finish", isPresented: $showPurchaseMessage) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(purchaseMessage ?? String(localized: "Try again."))
        }
    }

    private func present(_ message: String) {
        purchaseMessage = message
        showPurchaseMessage = true
    }
}
