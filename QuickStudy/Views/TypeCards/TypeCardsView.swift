//
//  TypeCardsView.swift
//  QuickStudy
//

import SwiftUI

struct TypeCardsView: View {
    let onSaved: ([UUID]) -> Void

    @Environment(StudyViewModel.self) private var studyViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = TypeCardsViewModel()
    @State private var showDiscardAlert = false

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.base) {
                    TextField("Set title", text: $viewModel.title)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .padding(Spacing.base)
                        .appGlassCard(cornerRadius: AppRadius.lg)

                    ForEach(Array($viewModel.entries.enumerated()), id: \.element.id) { index, $entry in
                        TypeCardRow(
                            index: index + 1,
                            entry: $entry,
                            canRemove: viewModel.entries.count > 1,
                            onRemove: {
                                withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { viewModel.removeEntry(id: entry.id) }
                                AccessibilityNotification.Announcement(String(localized: "Card removed")).post()
                            }
                        )
                        .appTransition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button {
                        withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) {
                            viewModel.addEntry()
                        }
                        AccessibilityNotification.Announcement(String(localized: "Card \(viewModel.entries.count) added")).post()
                    } label: {
                        HStack(spacing: Spacing.sm) {
                            Image(systemName: "plus")
                                .accessibilityHidden(true)
                            Text("Add another card")
                        }
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, Spacing.md)
                    }
                    .buttonStyle(.plain)
                    .appGlassCard(cornerRadius: AppRadius.md)

                    if viewModel.wantsMoreCards {
                        Text("Four or more cards make better quiz questions, because each card's answer becomes a wrong option for the others.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(Spacing.lg)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: viewModel.entries.count)
            .background(BackgroundView())
            .navigationTitle("Type cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if viewModel.hasContent {
                            showDiscardAlert = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(viewModel.saveLabel) {
                        let set = viewModel.makeSet()
                        studyViewModel.savedSets.insert(set, at: 0)
                        studyViewModel.saveSavedSets()
                        onSaved(set.cards.map(\.id))
                        dismiss()
                    }
                    .disabled(!viewModel.canSave)
                    .accessibilityHint(viewModel.saveHint)
                }
            }
        }
        .interactiveDismissDisabled(viewModel.hasContent)
        .alert("Discard Cards?", isPresented: $showDiscardAlert) {
            Button("Discard Cards", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The cards you typed won't be saved.")
        }
    }
}
