import CloudKit
import CryptoKit
import UIKit

@MainActor
final class CloudProgressBackup {
    static let shared = CloudProgressBackup()
    static let changed = Notification.Name("tengely.cloudBackup.changed")

    private struct Link: Codable {
        let account: String
        let revision: String
        let digest: Data
    }

    private enum Failure: Error {
        case accountUnavailable, accountChanged, copyChanged, unreadableCopy, localChanges
    }

    private let defaults = UserDefaults.standard
    private let linkKey = "tengely.cloudBackup.link"
    private let recordID = CKRecord.ID(recordName: "progress-backup")
    private lazy var container = CKContainer(identifier: "iCloud.kz.financial-literacy.FinLit")
    private var pending: Task<Void, Never>?
    private var link: Link? {
        get { defaults.data(forKey: linkKey).flatMap { try? JSONDecoder().decode(Link.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: linkKey) }
    }

    private(set) var isBusy = false
    private(set) var isAvailable = false
    private(set) var copyDate: Date?
    private(set) var message: String?
    struct CopyVersion: Equatable {
        fileprivate let account: String
        fileprivate let revision: String?
    }

    private(set) var copyVersion: CopyVersion?
    var isEnabled: Bool { link != nil }
    var hasCopy: Bool { copyDate != nil }
    var isPaused: Bool {
        guard let link else { return false }
        return !isAvailable || !hasCopy
            || copyVersion != CopyVersion(account: link.account, revision: link.revision)
    }

    private init() {}

    func start() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(localDataChanged),
            name: UserDefaults.didChangeNotification, object: defaults
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(localDataChanged),
            name: UIApplication.didBecomeActiveNotification, object: nil
        )
        localDataChanged()
    }

    @objc private nonisolated func localDataChanged() {
        Task { @MainActor [weak self] in self?.scheduleSave() }
    }

    private func scheduleSave() {
        guard isEnabled, !isBusy else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
            await self?.saveAutomatically()
        }
    }

    func refresh() async {
        await perform {
            let account = try await self.account()
            let record = try await self.fetch()
            self.show(record, account: account)
            if let link = self.link, link.account != account || link.revision != record?.recordChangeTag
                || !self.hasCopy {
                throw Failure.copyChanged
            }
        }
    }

    func save(replacing expected: CopyVersion?) async {
        var saved = false
        await perform {
            let account = try await self.account()
            let record = try await self.fetch()
            try self.checkVersion(expected, record: record, account: account)
            try await self.saveProgress(account: account, record: record)
            saved = true
        }
        if saved { scheduleSave() }
    }

    func restore(version: CopyVersion?, canApply: () -> Bool) async -> Bool {
        var restored = false
        await perform {
            let local = ProgressBackup()
            let account = try await self.account()
            let record = try await self.fetch(includePayload: true)
            try self.checkVersion(version, record: record, account: account)
            guard let record, let revision = record.recordChangeTag,
                  let asset = record["payload"] as? CKAsset, let url = asset.fileURL
            else { throw Failure.unreadableCopy }
            let data = try Data(contentsOf: url)
            let backup = try JSONDecoder().decode(ProgressBackup.self, from: data)
            guard try await self.account() == account else { throw Failure.accountChanged }
            guard canApply(), ProgressBackup() == local else { throw Failure.localChanges }
            try backup.restore()
            AppStorage.shared.reloadAfterBackup()
            GamificationManager.shared.reloadAfterBackup()
            self.link = Link(account: account, revision: revision, digest: try Self.digest(Self.encode(ProgressBackup())))
            self.message = L10n.text("Прогресс восстановлен.")
            restored = true
        }
        return restored
    }

    func deleteCopy(version: CopyVersion?) async {
        await perform {
            let account = try await self.account()
            let record = try await self.fetch(includePayload: true)
            try self.checkVersion(version, record: record, account: account)
            guard let record, record["payload"] != nil else { throw Failure.copyChanged }
            guard try await self.account() == account else { throw Failure.accountChanged }
            record["payload"] = nil
            record["hasPayload"] = false as NSNumber
            // Save the removal with the current change tag, so a stale device
            // cannot delete a newer backup or recreate a copy automatically.
            let saved = try await self.commit(record)
            self.link = nil
            self.show(saved, account: account)
            self.message = L10n.text("Копия удалена из iCloud.")
        }
    }

    func stopOnThisDevice() {
        guard !isBusy else { return }
        pending?.cancel()
        link = nil
        message = L10n.text("Автосохранение на этом устройстве выключено.")
        notify()
    }

    private func saveAutomatically() async {
        guard !isBusy, let link else { return }
        var saved = false
        // Check for changes before going to the network.
        guard let data = try? Self.encode(ProgressBackup()), Self.digest(data) != link.digest else { return }
        await perform {
            let account = try await self.account()
            guard account == link.account else { throw Failure.accountChanged }
            let record = try await self.fetch()
            self.show(record, account: account)
            guard record?.recordChangeTag == link.revision, self.hasCopy
            else { throw Failure.copyChanged }
            try await self.saveProgress(account: account, record: record)
            saved = true
        }
        if saved { scheduleSave() }
    }

    private func saveProgress(account: String, record: CKRecord?) async throws {
        guard try await self.account() == account else { throw Failure.accountChanged }
        let data = try Self.encode(ProgressBackup())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: url) }
        let updated = record ?? CKRecord(recordType: "TengelyProgressBackup", recordID: recordID)
        updated["payload"] = CKAsset(fileURL: url)
        updated["hasPayload"] = true as NSNumber
        let saved = try await commit(updated)
        guard let revision = saved.recordChangeTag else { throw Failure.unreadableCopy }
        link = Link(account: account, revision: revision, digest: Self.digest(data))
        show(saved, account: account)
        message = L10n.text("Копия сохранена в iCloud.")
    }

    private func account() async throws -> String {
        guard try await container.accountStatus() == .available else { throw Failure.accountUnavailable }
        return try await container.userRecordID().recordName
    }

    private func fetch(includePayload: Bool = false) async throws -> CKRecord? {
        let keys = includePayload ? ["hasPayload", "payload"] : ["hasPayload"]
        let results = try await container.privateCloudDatabase.records(for: [recordID], desiredKeys: keys)
        guard let result = results[recordID] else { throw Failure.unreadableCopy }
        do { return try result.get() }
        catch let error as CKError where error.code == .unknownItem { return nil }
    }

    private func commit(_ record: CKRecord) async throws -> CKRecord {
        let result = try await container.privateCloudDatabase.modifyRecords(
            saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged
        )
        guard let saved = result.saveResults[record.recordID] else { throw Failure.unreadableCopy }
        return try saved.get()
    }

    private func checkVersion(_ expected: CopyVersion?, record: CKRecord?, account: String) throws {
        show(record, account: account)
        guard expected?.account == account else { throw Failure.accountChanged }
        guard expected == copyVersion else { throw Failure.copyChanged }
    }

    private func show(_ record: CKRecord?, account: String) {
        isAvailable = true
        copyVersion = CopyVersion(account: account, revision: record?.recordChangeTag)
        copyDate = (record?["hasPayload"] as? NSNumber)?.boolValue == true ? record?.modificationDate : nil
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        notify()
        defer { isBusy = false; notify() }
        do { try await operation() }
        catch Failure.accountUnavailable {
            isAvailable = false
            copyDate = nil
            message = L10n.text("Войдите в iCloud в настройках устройства и попробуйте снова.")
        } catch Failure.accountChanged {
            isAvailable = false
            message = L10n.text("Аккаунт iCloud изменился. Проверьте его и обновите статус копии.")
        } catch Failure.copyChanged {
            message = L10n.text("Копия iCloud изменилась. Проверьте её дату и выберите, какую версию сохранить.")
        } catch Failure.localChanges {
            message = L10n.text("Данные на устройстве изменились. Дождитесь окончания обработки и повторите восстановление.")
        } catch Failure.unreadableCopy, is DecodingError, is CocoaError {
            message = L10n.text("Не удалось прочитать или подготовить резервную копию.")
        } catch let error as CKError where error.code == .serverRecordChanged {
            isAvailable = false
            message = L10n.text("Копия iCloud изменилась. Проверьте её дату и выберите, какую версию сохранить.")
        } catch let error as CKError where error.code == .missingEntitlement || error.code == .badContainer {
            isAvailable = false
            message = L10n.text("В этой сборке iCloud ещё не настроен.")
        } catch {
            message = L10n.text("Не удалось завершить операцию с iCloud. Проверьте подключение и попробуйте снова.")
        }
    }

    private func notify() { NotificationCenter.default.post(name: Self.changed, object: nil) }

    private static func encode(_ backup: ProgressBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(backup)
    }

    private static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
}
