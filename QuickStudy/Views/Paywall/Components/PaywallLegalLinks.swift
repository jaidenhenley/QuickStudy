//
//  PaywallLegalLinks.swift
//  QuickStudy
//

import SwiftUI

/// App Store Guideline 3.1.2 requires both links. The store view's own copies disappear at the
/// largest text sizes and slide under the plan buttons in longer languages.
struct PaywallLegalLinks: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xl) {
                PaywallLegalLink(title: "Terms of Use", url: LegalLinks.termsOfUseURL)
                PaywallLegalLink(title: "Privacy Policy", url: LegalLinks.privacyPolicyURL)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                PaywallLegalLink(title: "Terms of Use", url: LegalLinks.termsOfUseURL)
                PaywallLegalLink(title: "Privacy Policy", url: LegalLinks.privacyPolicyURL)
            }
        }
    }
}
