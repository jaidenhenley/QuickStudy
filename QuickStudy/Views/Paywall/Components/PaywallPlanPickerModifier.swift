//
//  PaywallPlanPickerModifier.swift
//  QuickStudy
//

import StoreKit
import SwiftUI

/// The compact picker keeps both plans in view without scrolling, until accessibility text
/// sizes push the yearly plan off the edge of an iPhone.
struct PaywallPlanPickerModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content.subscriptionStoreControlStyle(.prominentPicker)
        } else {
            content.subscriptionStoreControlStyle(.compactPicker, placement: .bottomBar)
        }
    }
}
