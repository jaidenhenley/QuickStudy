//
//  CardsSavedSheet.swift
//  QuickStudy
//

import SwiftUI

struct CardsSavedSheet: View {
    let savedCount: Int
    let quizMinutes: Int
    let onQuiz: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var badgeSize = 64.0
    @State private var contentHeight: CGFloat = 0
    @State private var appeared = false

    var body: some View {
        let fittedHeight = contentHeight + 44 * 2 + Spacing.base * 2 + Spacing.lg * 3

        VStack(spacing: Spacing.base) {
            ScrollView {
                VStack(spacing: Spacing.base) {
                    Image(systemName: "checkmark")
                        .font(.title)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: badgeSize, height: badgeSize)
                        .background(Theme.primary, in: Circle())
                        .appSymbolBounce(value: appeared)
                        .accessibilityHidden(true)

                    Text("\(savedCount) cards saved")
                        .font(.title2)
                        .fontWeight(.bold)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    Text("Try them now while your notes are fresh. It takes about \(quizMinutes) minutes.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, Spacing.sm)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)

            Button {
                onQuiz()
                dismiss()
            } label: {
                Text("Quiz Me Now")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .appProminentButtonStyle(tint: Theme.primaryFill)
            .buttonBorderShape(.capsule)

            Button {
                dismiss()
            } label: {
                Text("Later")
                    .font(.headline)
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(Spacing.lg)
        .background(BackgroundView())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [contentHeight == 0 ? .medium : .height(fittedHeight)])
        .presentationDragIndicator(.visible)
        .onAppear { appeared = true }
    }
}
