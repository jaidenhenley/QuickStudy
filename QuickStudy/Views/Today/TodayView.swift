//
//  TodayView.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 4/30/26.
//

import SwiftUI

struct TodayView: View {
    @Environment(StudyViewModel.self) var studyViewModel
    @Environment(AppState.self) var appState
    @Environment(TodayViewModel.self) var todayViewModel
    @Environment(SessionStore.self) var sessionStore
    @Environment(AISettings.self) var aiSettings
    @Environment(NetworkMonitor.self) var networkMonitor
    @Environment(StoreController.self) var store
    @Environment(AnalyticsRecorder.self) var analytics
    @Environment(DraftStore.self) var draftStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showSettings = false
    @State private var showPaywall = false
    @State private var quizRoute: TodayViewModel.QuizRoute?
    @State private var suggestedSetID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Today")
                    .font(.system(size: 40, weight: .bold))
                    .accessibilityAddTraits(.isHeader)

                if !networkMonitor.isOnline && (aiSettings.mode == .externalAPI || store.willUseHostedGeneration) {
                    OfflineBanner(
                        draftsOnDevice: aiSettings.mode == .onDevice && AIController.isOnDeviceModelAvailable,
                        canSwitchToOnDevice: aiSettings.mode == .externalAPI && !store.willUseHostedGeneration,
                        onOpenSettings: { showSettings = true }
                    )
                    .appTransition(.move(edge: .top).combined(with: .opacity))
                }

                if todayViewModel.showsGenerationsPill {
                    AICardsLeftView { showPaywall = true }
                        .appTransition(.opacity)
                }

                if let draft = draftStore.pending {
                    RecoveredDraftRow(draft: draft) { appState.selectedTab = .library }
                        .appTransition(.move(edge: .top).combined(with: .opacity))
                }

                let dateLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                    : AnyLayout(HStackLayout())

                dateLayout {
                    Text(formattedDate)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(spokenDate)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer()
                    }
                    if todayViewModel.streakCount > 0 {
                        NavigationLink {
                            StreakView()
                        } label: {
                            Label {
                                Text("\(todayViewModel.streakCount) day streak")
                            } icon: {
                                Image(systemName: "flame.fill")
                            }
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.appStreak)
                            .frame(minHeight: 44, alignment: .trailing)
                            .contentShape(.rect)
                        }
                    }
                }

                if todayViewModel.todayCardCount == 0 {
                    TodayEmptyView()
                } else {
                    SessionCard {
                        quizRoute = todayViewModel.sessionRoute(study: studyViewModel)
                    }

                    if let weakest = todayViewModel.weakestCard {
                        Group {
                            Text("WEAKEST CARD")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                                .tracking(1)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.top, Spacing.sm)

                            if let route = todayViewModel.weakestRoute(study: studyViewModel) {
                                Button {
                                    quizRoute = route
                                } label: {
                                    WeakestCardRow(weakest: weakest)
                                }
                                .buttonStyle(.plain)
                                .appTransition(.opacity)
                            } else {
                                WeakestCardRow(weakest: weakest)
                                    .appTransition(.opacity)
                            }
                        }
                        .appTransition(.opacity)
                        .appAnimation(Motion.standard, value: todayViewModel.weakestCard?.id)
                    }

                    if studyViewModel.canGenerateSuggestions, todayViewModel.canGenerate, let suggestion = todayViewModel.suggestion {
                        Group {
                            Text("SUGGESTED")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                                .tracking(1)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.top, Spacing.sm)
                            SuggestionRow(suggestion: suggestion) { setID in
                                if studyViewModel.savedSets.contains(where: { $0.id == setID }) {
                                    suggestedSetID = setID
                                }
                            }
                        }
                        .appTransition(.opacity)
                    }
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.top, Spacing.sm)
            .padding(.bottom, Spacing.xl)
            .appReadableWidth(alignment: .leading)
            .appAnimation(Motion.standard, value: networkMonitor.isOnline)
            .appAnimation(Motion.standard, value: draftStore.pending?.id)
        }
        .background(BackgroundView())
        .navigationDestination(item: $quizRoute) { route in
            QuizSessionView(cards: route.cards)
                .environment(studyViewModel)
        }
        .navigationDestination(item: $suggestedSetID) { setID in
            if let set = studyViewModel.savedSets.first(where: { $0.id == setID }) {
                StudySetDetailView(set: set)
            }
        }
        // Settings can change cloud consent and sample data, which Today derives from.
        .sheet(isPresented: $showSettings, onDismiss: refreshToday) { SettingsView() }
        .paywallSheet(isPresented: $showPaywall, surface: .pill)
        .onAppear { withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { refreshToday() } }
        .onChange(of: studyViewModel.savedSets) { _, _ in
            withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { refreshToday() }
        }
        .onChange(of: sessionStore.sessions.count) { _, _ in
            withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { refreshToday() }
        }
        .onChange(of: store.isPro) { _, _ in
            withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { refreshToday() }
        }
        .onChange(of: store.hostedRemaining) { _, _ in
            withAnimation(reduceMotion ? Motion.crossfade : Motion.snappy) { refreshToday() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Settings")
            }
        }
    }

    private func refreshToday() {
        todayViewModel.updateFromStudy(studyViewModel, sessions: sessionStore, store: store)
        analytics.record(.generationsUsed(bucket: todayViewModel.generationsUsedBucket))
        if !todayViewModel.canGenerate { analytics.record(.allowanceExhausted) }
    }

    private var spokenDate: String {
        Date().formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var formattedDate: String {
        let now = Date()
        let weekday = now.formatted(.dateTime.weekday(.wide))
        let monthDay = now.formatted(.dateTime.month(.abbreviated).day())
        return String(localized: "\(weekday) · \(monthDay)").localizedUppercase
    }
}
