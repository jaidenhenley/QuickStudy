//
//  ProWelcomeView.swift
//  QuickStudy
//

import SwiftUI

struct ProWelcomeView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        Image(systemName: "sparkles")
                            .font(.largeTitle)
                            .fontWeight(.semibold)
                            .foregroundStyle(.appAIAccent)
                            .appSymbolBounce(value: appeared)
                            .accessibilityHidden(true)
                            .appStagedReveal(0, shown: appeared)

                        Text("You're on QuickStudy Pro")
                            .font(.title)
                            .fontWeight(.bold)
                            .accessibilityAddTraits(.isHeader)
                            .appStagedReveal(1, shown: appeared)

                        Text("You now have \(ProProduct.hostedMonthlyLimit) cloud generations a month. Long documents count as one generation per \(ProProduct.generationUnitCharacters.formatted()) characters.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .appStagedReveal(2, shown: appeared)
                    }

                    VStack(alignment: .leading, spacing: Spacing.md) {
                        ForEach(Array(ProFeature.allCases.enumerated()), id: \.element) { index, feature in
                            PaywallFeatureRow(feature: feature)
                                .appStagedReveal(3 + index, shown: appeared)
                        }
                    }
                }
                .padding(Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                dismiss()
            } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .appProminentButtonStyle(tint: Theme.primaryFill)
            .padding(.horizontal, Spacing.lg)
            .padding(.bottom, Spacing.lg)
        }
        .background(BackgroundView())
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: appeared) { _, new in new }
        .onAppear {
            appeared = true
        }
    }
}
