import Foundation
import Observation
import SwiftUI
import UIKit

enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@MainActor
@Observable
final class AppearanceStore {
    static let shared = AppearanceStore()

    private static let modeKey = "broscanner.appearance.mode"
    @ObservationIgnored private let defaults: UserDefaults?

    var mode: AppearanceMode {
        didSet {
            defaults?.set(mode.rawValue, forKey: Self.modeKey)
        }
    }

    convenience init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let isTest = environment["BRO_SCANNER_TEST_STORE"] != nil
        self.init(defaults: isTest ? nil : .standard)
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let raw = defaults?.string(forKey: Self.modeKey),
           let saved = AppearanceMode(rawValue: raw) {
            self.mode = saved
        } else {
            self.mode = .system
        }
    }
}
