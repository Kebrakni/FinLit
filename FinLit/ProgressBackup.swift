import Foundation

/// Only these app-owned keys belong in a backup. Consent, Apple and Firebase
/// credentials, and the battle room identity stay with their original device.
struct ProgressBackup: Codable, Equatable {
    private static let schemaVersion = 1
    private(set) var version = Self.schemaVersion
    private(set) var blobs: [String: Data]
    private(set) var lists: [String: [String]]
    private(set) var rules: [String: [String: String]]

    init(defaults: UserDefaults = .standard) {
        blobs = Dictionary(uniqueKeysWithValues: Self.blobKeys.compactMap { key in
            defaults.data(forKey: key).map { (key, $0) }
        })
        lists = Dictionary(uniqueKeysWithValues: AppStorage.backupListKeys.compactMap { key in
            defaults.stringArray(forKey: key).map { (key, $0.sorted()) }
        })
        rules = Dictionary(uniqueKeysWithValues: LearnedCategoryRules.backupKeys.compactMap { key in
            (defaults.dictionary(forKey: key) as? [String: String]).map { (key, $0) }
        })
    }

    private static var blobKeys: [String] {
        AppStorage.backupBlobKeys + [GamificationManager.profileKey]
    }

    func validate() throws {
        guard version == Self.schemaVersion,
              Set(blobs.keys).isSubset(of: Self.blobKeys),
              Set(lists.keys).isSubset(of: AppStorage.backupListKeys),
              Set(rules.keys).isSubset(of: LearnedCategoryRules.backupKeys),
              AppStorage.isValidBackup(blobs),
              GamificationManager.isValidBackup(blobs[GamificationManager.profileKey]),
              rules.values.allSatisfy({ $0.values.allSatisfy { TxCategory(aiCode: $0) != nil } })
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    func restore(into defaults: UserDefaults = .standard) throws {
        try validate()
        for key in Self.blobKeys { defaults.set(blobs[key], forKey: key) }
        for key in AppStorage.backupListKeys { defaults.set(lists[key], forKey: key) }
        for key in LearnedCategoryRules.backupKeys { defaults.set(rules[key], forKey: key) }
    }
}
