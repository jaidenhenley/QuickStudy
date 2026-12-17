//
//  PaywallFeatureRow.swift
//  QuickStudy
//

import SwiftUI

struct PaywallFeatureRow: View {
    let feature: ProFeature

    @ScaledMetric(relativeTo: .headline) private var iconWidth = 26.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            Image(systemName: feature.symbol)
                .font(.headline)
                .foregroundStyle(.appPrimary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            Text(feature.text)
                .font(.callout)
                // The store view proposes a tight height, which truncates long translations.
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
