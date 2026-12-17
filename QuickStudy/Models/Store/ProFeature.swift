//
//  ProFeature.swift
//  QuickStudy
//

import Foundation

enum ProFeature: CaseIterable {
    case monthlyGenerations, everyDevice, keepsDrafting

    var symbol: String {
        switch self {
        case .keepsDrafting: "brain"
        case .everyDevice: "iphone"
        case .monthlyGenerations: "sparkles"
        }
    }

    var text: LocalizedStringResource {
        switch self {
        case .monthlyGenerations: "\(ProProduct.hostedMonthlyLimit) generations a month instead of \(GenerationAllowance.monthlyLimit)"
        case .everyDevice: "Works on iPhones without Apple Intelligence"
        case .keepsDrafting: "Keeps drafting when Apple's daily limit runs out"
        }
    }
}
