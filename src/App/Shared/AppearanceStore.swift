import Foundation
import Observation
import SwiftUI
import UIKit

typealias AppearanceMode = BroAppearanceMode
typealias ThemePreset = BroPreset

@MainActor
@Observable
final class AppearanceStore {
    static let shared = AppearanceStore(
        defaults: AppearanceStore.defaultStorage(),
        syncsActivePalette: true
    )

    enum Defaults {
        static let mode: AppearanceMode = .system
        static let preset: ThemePreset = BroDesignDefaults.defaultPreset
    }

    enum StorageKey: String, CaseIterable {
        case mode = "broscanner.appearance.mode"
        case preset = "broscanner.appearance.preset"
    }

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let syncsActivePalette: Bool
    @ObservationIgnored private var isPersisting = true

    var mode: AppearanceMode {
        didSet {
            guard isPersisting else { return }
            defaults?.set(mode.rawValue, forKey: StorageKey.mode.rawValue)
        }
    }

    var preset: ThemePreset {
        didSet {
            if syncsActivePalette {
                BroActivePalette.shared.preset = preset
            }
            guard isPersisting else { return }
            defaults?.set(preset.rawValue, forKey: StorageKey.preset.rawValue)
        }
    }

    var isIsolated: Bool { defaults == nil }

    var accentColor: Color { preset.accentColor }
    var onAccentColor: Color { preset.onAccentColor }
    var heroSurfaceColor: Color { preset.heroSurfaceColor }
    var heroHighlightColor: Color { preset.heroHighlightColor }
    var paperColor: Color { preset.paperColor }
    var cardColor: Color { preset.cardColor }

    nonisolated static func isIsolated(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment["BRO_SCANNER_TEST_STORE"] != nil
    }

    static func defaultStorage(environment: [String: String] = ProcessInfo.processInfo.environment) -> UserDefaults? {
        isIsolated(environment: environment) ? nil : .standard
    }

    convenience init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        syncsActivePalette: Bool = false
    ) {
        self.init(
            defaults: Self.defaultStorage(environment: environment),
            syncsActivePalette: syncsActivePalette
        )
    }

    init(defaults: UserDefaults?, syncsActivePalette: Bool = false) {
        self.defaults = defaults
        self.syncsActivePalette = syncsActivePalette
        if let rawMode = defaults?.string(forKey: StorageKey.mode.rawValue),
           let savedMode = AppearanceMode(rawValue: rawMode) {
            self.mode = savedMode
        } else {
            self.mode = Defaults.mode
        }
        if let rawPreset = defaults?.string(forKey: StorageKey.preset.rawValue),
           let savedPreset = ThemePreset(rawValue: rawPreset) {
            self.preset = savedPreset
        } else {
            self.preset = Defaults.preset
        }
        if syncsActivePalette {
            BroActivePalette.shared.preset = self.preset
        }
    }

    func resetDefaults() {
        isPersisting = false
        mode = Defaults.mode
        preset = Defaults.preset
        isPersisting = true
        for key in StorageKey.allCases {
            defaults?.removeObject(forKey: key.rawValue)
        }
    }
}
