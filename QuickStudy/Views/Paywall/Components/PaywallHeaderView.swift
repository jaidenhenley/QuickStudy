//
//  PaywallHeaderView.swift
//  QuickStudy
//

import SwiftUI

struct PaywallHeaderView: View {
    let surface: PaywallSurface?

    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Image(systemName: "sparkles")
                .font(.largeTitle)
                .fontWeight(.semibold)
                .foregroundStyle(.appAIAccent)
                .appSymbolBounce(value: appeared)
                .accessibilityHidden(true)
                .appStagedReveal(0, shown: appeared)

            Text("QuickStudy Pro")
                .font(.title)
                .fontWeight(.bold)
                .accessibilityAddTraits(.isHeader)
                .appStagedReveal(1, shown: appeared)

            if surface == .exhausted {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text("Your free generations for this month are used up.")
                        .font(.body)
                        // The store view proposes a tight height, which cut this sentence short.
                        .fixedSize(horizontal: false, vertical: true)
                    Text("They reset on \(GenerationAllowance.resetDate().formatted(.dateTime.month(.wide).day())).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Spacing.sm)
            }

            VStack(alignment: .leading, spacing: Spacing.md) {
                ForEach(Array(ProFeature.allCases.enumerated()), id: \.element) { index, feature in
                    PaywallFeatureRow(feature: feature)
                        .appStagedReveal(2 + index, shown: appeared)
                }
            }
            .padding(.top, Spacing.xs)

            Text("Quizzes, typed cards and streaks are always free. Long documents count as more than one generation.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Pro sends your scanned text to QuickStudy's server, where Anthropic's Claude generates cards and deletes the text within 30 days.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            PaywallLegalLinks()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, Spacing.lg)
        .onAppear {
            appeared = true
        }
    }
}
