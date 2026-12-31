import Foundation
import SwiftUI
import Testing
import UIKit
@testable import BroScanner

@Suite("BroDesign Sync, Palette Parity & AppearanceStore")
struct BroDesignAdoptionTests {
    private struct RGBA: Equatable {
        let r: Int
        let g: Int
        let b: Int
        let a: Int
    }

    private func resolveRGBA(_ color: UIColor, style: UIUserInterfaceStyle) -> RGBA {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let resolved = color.resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        let ok = resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        #expect(ok)
        return RGBA(
            r: Int((r * 255.0).rounded()),
            g: Int((g * 255.0).rounded()),
            b: Int((b * 255.0).rounded()),
            a: Int((a * 255.0).rounded())
        )
    }

    @Test("Default preset is Indigo and matches AccentColor.colorset literal RGBA in Light and Dark")
    func defaultPresetAndAccentColorsetMatchLiteralRGBA() throws {
        #expect(BroDesignDefaults.defaultPreset == .indigo)

        let expectedLight = RGBA(r: 0x43, g: 0x38, b: 0xCA, a: 0xFF) // #4338CA
        let expectedDark = RGBA(r: 0xA5, g: 0xB4, b: 0xFC, a: 0xFF)  // #A5B4FC

        let indigoPalette = BroPreset.indigo.palette
        #expect(resolveRGBA(indigoPalette.accentUIColor, style: .light) == expectedLight)
        #expect(resolveRGBA(indigoPalette.accentUIColor, style: .dark) == expectedDark)

        let assetAccent = try #require(
            UIColor(named: "AccentColor", in: Bundle.main, compatibleWith: nil)
        )
        #expect(resolveRGBA(assetAccent, style: .light) == expectedLight)
        #expect(resolveRGBA(assetAccent, style: .dark) == expectedDark)
    }

    @Test("AA-hardened Ocean Light accent and Light negative status match literal RGBA")
    func aaHardenedTokensMatchLiteralRGBA() {
        let oceanLight = resolveRGBA(BroPreset.ocean.palette.accentUIColor, style: .light)
        #expect(oceanLight == RGBA(r: 0x0E, g: 0x74, b: 0x90, a: 0xFF)) // #0E7490

        let negativeLight = resolveRGBA(BroColor.statusNegativeUIColor, style: .light)
        #expect(negativeLight == RGBA(r: 0xB9, g: 0x1C, b: 0x1C, a: 0xFF)) // #B91C1C
    }

    @Test("AppearanceStore persists mode and preset keys, respects BRO_SCANNER_TEST_STORE, and drives BroActivePalette live")
    @MainActor
    func appearanceStorePersistenceIsolationAndLiveSwitching() throws {
        let suiteName = "bro-scanner-appearance-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let previousActivePreset = BroActivePalette.shared.preset
        defer { BroActivePalette.shared.preset = previousActivePreset }

        // Defaults: .system mode, .indigo preset
        let store = AppearanceStore(defaults: defaults, syncsActivePalette: true)
        #expect(store.mode == .system)
        #expect(store.preset == .indigo)
        #expect(BroActivePalette.shared.preset == .indigo)
        #expect(!store.isIsolated)

        // Mutate mode & preset and verify exact storage keys + live BroActivePalette updates
        store.mode = .dark
        store.preset = .ocean
        #expect(defaults.string(forKey: "broscanner.appearance.mode") == "dark")
        #expect(defaults.string(forKey: "broscanner.appearance.preset") == "ocean")
        #expect(BroActivePalette.shared.preset == .ocean)
        #expect(
            resolveRGBA(UIColor(BroColor.accent), style: .light)
                == resolveRGBA(BroPreset.ocean.palette.accentUIColor, style: .light)
        )

        // Reload from persisted defaults
        let reloaded = AppearanceStore(defaults: defaults, syncsActivePalette: false)
        #expect(reloaded.mode == .dark)
        #expect(reloaded.preset == .ocean)

        // Live switch through every preset updates BroActivePalette & BroColor.accent
        for preset in BroPreset.allCases {
            store.preset = preset
            #expect(BroActivePalette.shared.preset == preset)
            #expect(
                resolveRGBA(UIColor(BroColor.accent), style: .light)
                    == resolveRGBA(preset.palette.accentUIColor, style: .light)
            )
            #expect(
                resolveRGBA(UIColor(BroColor.accent), style: .dark)
                    == resolveRGBA(preset.palette.accentUIColor, style: .dark)
            )
        }

        // BRO_SCANNER_TEST_STORE isolation uses nil defaults
        let isolated = AppearanceStore(
            environment: ["BRO_SCANNER_TEST_STORE": "temporary"],
            syncsActivePalette: false
        )
        #expect(isolated.isIsolated)
        #expect(isolated.mode == .system)
        #expect(isolated.preset == .indigo)

        // Reset clears keys and restores defaults
        store.resetDefaults()
        #expect(store.mode == .system)
        #expect(store.preset == .indigo)
        #expect(defaults.string(forKey: "broscanner.appearance.mode") == nil)
        #expect(defaults.string(forKey: "broscanner.appearance.preset") == nil)
    }
}
