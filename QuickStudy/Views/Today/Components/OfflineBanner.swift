//
//  OfflineBanner.swift
//  QuickStudy
//

import SwiftUI

struct OfflineBanner: View {
    /// The next draft falls back to this iPhone's own model, so nothing is blocked.
    let draftsOnDevice: Bool
    let canSwitchToOnDevice: Bool
    let onOpenSettings: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm))
            : AnyLayout(HStackLayout(spacing: Spacing.md))

        Button(action: onOpenSettings) {
            layout {
                Image(systemName: "wifi.slash")
                    .font(.subheadline)
                    .foregroundStyle(Theme.warning)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.leading)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.md)
        }
        .buttonStyle(.plain)
        .appGlassCard(cornerRadius: AppRadius.lg)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Settings")
    }

    private var title: String {
        draftsOnDevice
            ? String(localized: "You're offline. Cards will be drafted on this iPhone.")
            : String(localized: "You're offline. Card generation needs a connection.")
    }

    private var subtitle: String? {
        guard !draftsOnDevice else { return nil }
        return canSwitchToOnDevice
            ? String(localized: "Switch to On-Device in Settings to keep generating")
            : String(localized: "Generation will resume once you're back online")
    }
}
