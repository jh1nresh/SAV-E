import CoreText
import Foundation
import SwiftUI
import UIKit

enum SaveInkPalette {
    static let ink = Color(hex: "1E1D1B")
    static let paper = Color(hex: "FAF9F4")
}

enum SaveInkType {
    static let faceName = "Iansui-Ink"
    private static let register: Void = {
        let candidates = [
            Bundle.main.url(forResource: "Iansui-Ink", withExtension: "ttf", subdirectory: "DisplayFont"),
            Bundle.main.url(forResource: "Iansui-Ink", withExtension: "ttf"),
        ]
        if let url = candidates.compactMap({ $0 }).first {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = register
        let name = UIFont(name: faceName, size: size) != nil ? faceName : "Iansui-Regular"
        return Font.custom(name, size: size, relativeTo: style)
    }

    static var shop: Font { font(23, relativeTo: .title3) }
    static var secondaryButton: Font { font(19, relativeTo: .body) }
}

enum SaveInkLaunch {
    static var defaults: UserDefaults {
        guard let raw = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--savvy-ink-suite=") }) else {
            return .standard
        }
        let name = String(raw.dropFirst("--savvy-ink-suite=".count))
        return UserDefaults(suiteName: name) ?? .standard
    }
}

enum SaveInkAccountPurgeError: Error {
    case unreadablePlaces
}

struct SaveInkSavedPlaceRecord: Codable, Equatable {
    var id: String
    var name: String
    var stampName: String
    var street: String
    var blurb: String
    var sourceLabel: String
    var detailNote: String
    /// Nil on records saved before accounts were recorded, and while signed out.
    var ownerSubject: String? = nil
}

enum SaveInkNotebookStore {
    private static func placesDefaults(for defaults: UserDefaults) -> UserDefaults {
        guard defaults === UserDefaults.standard else { return defaults }
        let shared = SavePlaceLinkGate.sharedPlacesDefaults()
        let key = SavePlaceLinkGate.placesKey
        if shared.data(forKey: key) == nil, let legacy = defaults.data(forKey: key) {
            shared.set(legacy, forKey: key)
        }
        return shared
    }

    /// Removes this account's historical ink visits and name saves during account deletion.
    /// Other accounts' rows stay intact; corrupted storage fails closed.
    static func purgeAccount(_ owner: String, defaults: UserDefaults = .standard) throws {
        guard !owner.isEmpty else { return }
        defaults.removeObject(forKey: "save.ink.visits.v1.\(owner)")
        let store = placesDefaults(for: defaults)
        let key = SavePlaceLinkGate.placesKey
        guard let data = store.data(forKey: key) else { return }
        guard let records = try? JSONDecoder().decode([SaveInkSavedPlaceRecord].self, from: data) else {
            throw SaveInkAccountPurgeError.unreadablePlaces
        }
        let kept = records.filter { $0.ownerSubject != owner }
        guard kept.count != records.count else { return }
        if kept.isEmpty {
            store.removeObject(forKey: key)
            return
        }
        guard let encoded = try? JSONEncoder().encode(kept) else {
            throw SaveInkAccountPurgeError.unreadablePlaces
        }
        store.set(encoded, forKey: key)
    }
}

/// Tracks confirmed stamp IDs this device has already observed on or uploaded to
/// the remote backend per account, distinguishing never-synced offline saves
/// from previously synced stamps that were later deleted on another device.
final class SaveInkRemoteSyncedStampStore {
    static let shared = SaveInkRemoteSyncedStampStore()

    private let defaults: UserDefaults
    private let keyPrefix = "save.ink.remoteSyncedStampIDs.v1."

    init(defaults: UserDefaults = UserDefaults(suiteName: SAVEProductionConfig.appGroupSuiteName) ?? .standard) {
        self.defaults = defaults
    }

    func syncedIDs(for owner: String) -> Set<UUID> {
        guard !owner.isEmpty,
              let raw = defaults.stringArray(forKey: keyPrefix + owner) else {
            return []
        }
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    func recordSynced(_ ids: Set<UUID>, for owner: String) {
        guard !owner.isEmpty, !ids.isEmpty else { return }
        let merged = syncedIDs(for: owner).union(ids)
        defaults.set(merged.map(\.uuidString).sorted(), forKey: keyPrefix + owner)
    }

    func forgetSynced(_ ids: Set<UUID>, for owner: String) {
        guard !owner.isEmpty, !ids.isEmpty else { return }
        let remaining = syncedIDs(for: owner).subtracting(ids)
        if remaining.isEmpty {
            defaults.removeObject(forKey: keyPrefix + owner)
        } else {
            defaults.set(remaining.map(\.uuidString).sorted(), forKey: keyPrefix + owner)
        }
    }
}
