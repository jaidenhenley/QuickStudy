//
//  PaywallLegalLink.swift
//  QuickStudy
//

import SwiftUI

struct PaywallLegalLink: View {
    let title: LocalizedStringKey
    let url: URL

    var body: some View {
        Link(destination: url) {
            Text(title)
                .font(.footnote)
                .fontWeight(.medium)
                .foregroundStyle(.appPrimary)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        // Inside the store view a Link otherwise takes the purchase buttons' filled style.
        .buttonStyle(.borderless)
    }
}
