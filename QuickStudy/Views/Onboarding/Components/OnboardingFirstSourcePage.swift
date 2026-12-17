//
//  OnboardingFirstSourcePage.swift
//  QuickStudy
//

import SwiftUI

struct OnboardingFirstSourcePage: View {
    let focus: AccessibilityFocusState<OnboardingViewModel.Page?>.Binding
    let onChoose: (OnboardingViewModel.Choice) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("What are you studying?")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused(focus, equals: .firstSource)
                    Text("Use your real notes. Your first quiz is a few minutes away.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                GlassEffectContainer {
                    VStack(spacing: Spacing.md) {
                        OnboardingSourceRow(symbol: "camera", title: "Scan a page", detail: "Photo of notes or textbook") {
                            onChoose(.source(.scan))
                        }
                        OnboardingSourceRow(symbol: "photo.on.rectangle", title: "Choose a photo", detail: "Notes you already took a picture of") {
                            onChoose(.source(.photo))
                        }
                        OnboardingSourceRow(symbol: "doc.text", title: "Drop in a PDF", detail: "Lecture slides, readings, handouts") {
                            onChoose(.source(.pdf))
                        }
                        OnboardingSourceRow(symbol: "text.alignleft", title: "Paste text", detail: "Notes, lecture transcript, anything") {
                            onChoose(.source(.paste))
                        }
                    }
                }

                VStack(spacing: Spacing.sm) {
                    Button { onChoose(.demo) } label: {
                        Text("No notes with you? Try a sample set")
                            .font(.headline)
                            .foregroundStyle(Theme.primary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    Text("You'll be asked before anything leaves this iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.top, Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, Spacing.lg)
    }
}
