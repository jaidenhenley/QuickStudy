//
//  PaywallSheetModifier.swift
//  QuickStudy
//

import SwiftUI

struct PaywallSheetModifier: ViewModifier {
    @Binding var isPresented: Bool
    let surface: PaywallSurface?
    /// Runs once the welcome closes, so whatever it presents isn't dropped.
    let onUnlocked: () -> Void

    @Environment(StoreController.self) private var store

    @State private var unlockedFromPaywall = false
    @State private var showWelcome = false

    func body(content: Content) -> some View {
        content
            // The welcome waits for onDismiss: presenting it while the paywall is still
            // animating out would drop it.
            .sheet(isPresented: $isPresented, onDismiss: presentWelcomeIfUnlocked) {
                PaywallView(surface: surface)
            }
            .sheet(isPresented: $showWelcome, onDismiss: onUnlocked) {
                ProWelcomeView()
            }
            .onChange(of: store.isPro) { _, isPro in
                guard isPro, isPresented else { return }
                unlockedFromPaywall = true
                isPresented = false
            }
    }

    private func presentWelcomeIfUnlocked() {
        guard unlockedFromPaywall else { return }
        unlockedFromPaywall = false
        showWelcome = true
    }
}

extension View {
    func paywallSheet(
        isPresented: Binding<Bool>,
        surface: PaywallSurface?,
        onUnlocked: @escaping () -> Void = {}
    ) -> some View {
        modifier(PaywallSheetModifier(isPresented: isPresented, surface: surface, onUnlocked: onUnlocked))
    }
}
