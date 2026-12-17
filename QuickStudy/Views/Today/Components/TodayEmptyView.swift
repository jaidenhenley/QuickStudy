//
//  TodayEmptyView.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 9/8/26.
//

import SwiftUI

struct TodayEmptyView: View {
    @Environment(TodayViewModel.self) var todayViewModel
    @Environment(StudyViewModel.self) var studyViewModel
    @Environment(AppState.self) var appState

    @State private var navigateToPractice = false
    @State private var practiceCards: [StudyCard] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.base) {
            VStack(spacing: Spacing.md) {
                ZStack {
                    Circle()
                        .fill(Color.appPrimary.opacity(0.15))
                        .frame(width: 90, height: 90)
                    Circle()
                        .fill(Color.appPrimary)
                        .frame(width: 76, height: 76)
                    Image(systemName: todayViewModel.hasAnySets ? "checkmark" : "sparkles")
                        .font(.title)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.onPrimary)

                    Circle()
                        .fill(Theme.success)
                        .frame(width: 11, height: 11)
                        .offset(x: 46, y: -42)
                    Circle()
                        .fill(Color.appSecondary)
                        .frame(width: 8, height: 8)
                        .offset(x: 54, y: 8)
                    Circle()
                        .fill(.appStreak)
                        .frame(width: 8, height: 8)
                        .offset(x: -48, y: 32)
                }
                .accessibilityHidden(true)

                if todayViewModel.hasAnySets {
                    Text("All caught up")
                        .font(.title2)
                        .fontWeight(.bold)
                        .accessibilityAddTraits(.isHeader)

                    Text("No cards due today. New ones unlock as your review cycle picks back up.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if todayViewModel.hasReviewableCards {
                        Button {
                            practiceCards = todayViewModel.practiceAnywayCards(from: studyViewModel.savedSets)
                            navigateToPractice = true
                        } label: {
                            Text("Practice anyway")
                                .font(.headline)
                                .padding(.horizontal, Spacing.sm)
                        }
                        .appProminentButtonStyle(tint: Theme.primaryFill)

                        Text("Extra practice won't change when cards come back.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                } else {
                    Text("Build your first set")
                        .font(.title2)
                        .fontWeight(.bold)
                        .accessibilityAddTraits(.isHeader)

                    Text("Scan a page, drop in a PDF, or paste your notes. Your first cards start here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Button {
                        appState.opensNewSet = true
                        appState.selectedTab = .library
                    } label: {
                        Text("Make Your First Set")
                            .font(.headline)
                            .padding(.horizontal, Spacing.sm)
                    }
                    .appProminentButtonStyle(tint: Theme.primaryFill)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.xl)
            .appGlassCard(cornerRadius: AppRadius.xl)

            if !todayViewModel.upNext.isEmpty {
                Group {
                    Text("UP NEXT")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .tracking(1)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(todayViewModel.upNext) { entry in
                        if let set = studyViewModel.savedSets.first(where: { $0.id == entry.id }) {
                            NavigationLink {
                                StudySetDetailView(set: set)
                            } label: {
                                UpNextRow(entry: entry)
                            }
                            .buttonStyle(.plain)
                            .appTransition(.opacity.combined(with: .move(edge: .leading)))
                        }
                    }
                }
                .appAnimation(Motion.standard, value: todayViewModel.upNext.map(\.id))
            }
        }
        .navigationDestination(isPresented: $navigateToPractice) {
            QuizSessionView(cards: practiceCards)
                .environment(studyViewModel)
        }
    }
}
