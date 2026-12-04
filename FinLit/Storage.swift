import Foundation

struct StatementImportPlan {
    let newTransactions: [Transaction]
    let statementFrom: Date?
    let statementTo: Date?
    let newDays: [Date]
    let overlappingDays: [Date]
    let skippedTransactionCount: Int

    var hasOverlap: Bool { !overlappingDays.isEmpty }
    var isFullyOverlapping: Bool { newTransactions.isEmpty && hasOverlap }
    var newFrom: Date? { newDays.first }
    var newTo: Date? { newDays.last }
    var overlapFrom: Date? { overlappingDays.first }
    var overlapTo: Date? { overlappingDays.last }
}

final class AppStorage {
    static let shared = AppStorage()
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private let goalKey             = "goal_key_v1"
    private let goalCycleKey        = "goal_cycle_v1"
    private let challengesKey       = "challenges_key_v1"
    private let battleKey           = "battle_participants_v1"
    private let allTransactionsKey  = "all_transactions_v2"
    private let fingerprintsKey     = "used_pdf_fingerprints_v1"
    private let importedDaysKey     = "imported_statement_days_v1"
    private let netSavingsKey       = "pdf_net_savings_v1"
    private let aiChatMessagesKey   = "ai_chat_messages_v1"
    private let categoryReviewsKey = "category_reviews_v1"
    private var cachedTransactions: [Transaction]?

    // MARK: - Goal

    private struct GoalCycle: Codable {
        var goal: Goal?
        var completedSavings: Double
        var firstDay: Date?
        var existingFirstDayIDs: Set<String>
    }

    static var backupBlobKeys: [String] {
        let storage = shared
        return [storage.goalKey, storage.goalCycleKey, storage.challengesKey,
                storage.allTransactionsKey, storage.aiChatMessagesKey, storage.categoryReviewsKey]
    }

    static var backupListKeys: [String] { [shared.fingerprintsKey, shared.importedDaysKey] }

    static func isValidBackup(_ blobs: [String: Data]) -> Bool {
        let storage = shared
        let decoder = JSONDecoder()
        func accepts<T: Decodable>(_ type: T.Type, _ key: String) -> Bool {
            guard let data = blobs[key] else { return true }
            return (try? decoder.decode(type, from: data)) != nil
        }
        return accepts(Goal.self, storage.goalKey)
            && accepts(GoalCycle.self, storage.goalCycleKey)
            && accepts([Challenge].self, storage.challengesKey)
            && accepts([Transaction].self, storage.allTransactionsKey)
            && accepts([AIChatMessage].self, storage.aiChatMessagesKey)
            && accepts([String: CategoryReviewRecord].self, storage.categoryReviewsKey)
    }

    func reloadAfterBackup() {
        cachedTransactions = nil
        recalculateAndSaveNet()
        NotificationCenter.default.post(name: .transactionsUpdated, object: nil)
    }

    private func loadGoalCycle() -> GoalCycle {
        if let data = defaults.data(forKey: goalCycleKey),
           let cycle = try? JSONDecoder().decode(GoalCycle.self, from: data) { return cycle }
        let previous = defaults.data(forKey: goalKey).flatMap { try? JSONDecoder().decode(Goal.self, from: $0) }
        return GoalCycle(goal: previous ?? Goal(title: "New Phone", targetAmount: 350_000, savedAmount: 0, deadline: nil),
                         completedSavings: 0, firstDay: nil, existingFirstDayIDs: [])
    }

    private func saveGoalCycle(_ cycle: GoalCycle) -> Bool {
        guard let data = try? JSONEncoder().encode(cycle) else { return false }
        defaults.set(data, forKey: goalCycleKey)
        NotificationCenter.default.post(name: .pdfNetSavingsUpdated, object: nil)
        return true
    }

    func loadActiveGoal() -> Goal? { loadGoalCycle().goal }

    func loadGoal() -> Goal {
        loadActiveGoal() ?? Goal(title: "", targetAmount: 350_000, savedAmount: 0, deadline: nil)
    }

    private func isValidGoal(_ goal: Goal) -> Bool {
        goal.targetAmount.isFinite && goal.targetAmount > 0 && goal.targetAmount <= Transaction.maximumAmount
            && goal.savedAmount.isFinite && goal.savedAmount >= 0 && goal.savedAmount <= Transaction.maximumAmount
            && !goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func saveGoal(_ goal: Goal) {
        var cycle = loadGoalCycle()
        guard cycle.goal != nil, isValidGoal(goal) else { return }
        cycle.goal = goal
        _ = saveGoalCycle(cycle)
    }

    @discardableResult
    func completeGoal() -> Bool {
        let cycle = loadGoalCycle()
        guard let goal = cycle.goal else { return false }
        let savings = combinedSavings(for: cycle)
        guard savings >= goal.targetAmount else { return false }
        return archiveGoal(cycle, savings: savings)
    }

    @discardableResult
    func deleteGoal() -> Bool {
        let cycle = loadGoalCycle()
        guard cycle.goal != nil else { return false }
        return archiveGoal(cycle, savings: combinedSavings(for: cycle))
    }

    private func archiveGoal(_ previous: GoalCycle, savings: Double) -> Bool {
        var cycle = previous
        cycle.completedSavings += savings
        cycle.goal = nil
        cycle.firstDay = nil
        cycle.existingFirstDayIDs = []
        return saveGoalCycle(cycle)
    }

    @discardableResult
    func createGoal(_ goal: Goal, now: Date = Date()) -> Bool {
        var cycle = loadGoalCycle()
        guard cycle.goal == nil, isValidGoal(goal) else { return false }
        var newGoal = goal
        newGoal.savedAmount = 0
        let day = Calendar.current.startOfDay(for: now)
        cycle.goal = newGoal
        cycle.firstDay = day
        // Statements carry day dates. Exclude rows already on the device for
        // the first day while allowing new rows from that date and later.
        cycle.existingFirstDayIDs = Set(loadAllTransactions().filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.map(\.id))
        return saveGoalCycle(cycle)
    }

    func loadGoalStatementSavings() -> Double { statementSavings(for: loadGoalCycle()) }

    private func statementSavings(for cycle: GoalCycle) -> Double {
        guard cycle.goal != nil else { return 0 }
        guard let day = cycle.firstDay else { return max(loadPDFNetSavings(), 0) }
        let net = loadAllTransactions().reduce(0.0) { total, row in
            guard row.date >= day, !cycle.existingFirstDayIDs.contains(row.id) else { return total }
            return total + row.amount
        }
        return max(net, 0)
    }

    private func combinedSavings(for cycle: GoalCycle) -> Double {
        max(cycle.goal?.savedAmount ?? 0, 0) + statementSavings(for: cycle)
    }

    func loadCombinedSavings() -> Double {
        combinedSavings(for: loadGoalCycle())
    }

    func loadLifetimeSavings() -> Double {
        let cycle = loadGoalCycle()
        return cycle.completedSavings + combinedSavings(for: cycle)
    }

    func loadGoalIncludingStatementSavings() -> Goal {
        var goal = loadGoal()
        goal.savedAmount = loadCombinedSavings()
        return goal
    }

    // MARK: - Challenges

    func loadChallenges() -> [Challenge] {
        if let data = defaults.data(forKey: challengesKey),
           let items = try? JSONDecoder().decode([Challenge].self, from: data) { return items }
        return [Challenge(title: "Save 10k this week", type: .weeklySaving, createdAt: Date(), participants: ["You"])]
    }

    func saveChallenges(_ challenges: [Challenge]) {
        if let data = try? JSONEncoder().encode(challenges) {
            defaults.set(data, forKey: challengesKey)
        }
    }

    // MARK: - Battle Participants

    func loadBattleParticipants() -> [BattleParticipant] {
        if let data = defaults.data(forKey: battleKey),
           let items = try? JSONDecoder().decode([BattleParticipant].self, from: data) { return items }
        return []
    }

    func saveBattleParticipants(_ items: [BattleParticipant]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: battleKey)
        }
    }

    // MARK: - AI Chat

    func loadAIChatMessages() -> [AIChatMessage] {
        guard let data = defaults.data(forKey: aiChatMessagesKey),
              let messages = try? JSONDecoder().decode([AIChatMessage].self, from: data) else {
            return []
        }
        return messages
    }

    func saveAIChatMessages(_ messages: [AIChatMessage]) {
        // Bound local history so it cannot grow indefinitely.
        let recent = Array(messages.suffix(200))
        if let data = try? JSONEncoder().encode(recent) {
            defaults.set(data, forKey: aiChatMessagesKey)
        }
    }

    func clearAIChatMessages() {
        defaults.removeObject(forKey: aiChatMessagesKey)
    }

    // MARK: - Accumulated Transactions

    private func loadCategoryReviews() -> [String: CategoryReviewRecord] {
        guard let data = defaults.data(forKey: categoryReviewsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: CategoryReviewRecord].self, from: data)) ?? [:]
    }

    private func saveCategoryReviews(_ records: [String: CategoryReviewRecord]) {
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: categoryReviewsKey) }
    }

    func categoryReviewItems() -> [CategoryReviewItem] {
        let records = loadCategoryReviews()
        return loadAllTransactions().compactMap { transaction in
            if let record = records[transaction.id], record.snapshot.matches(transaction) {
                guard record.needsReview else { return nil }
                return CategoryReviewItem(transaction: transaction, suggestedCategory: record.suggestedCategory,
                                          reason: record.reason, fromAI: true)
            }
            if let manual = LearnedCategoryRules.manualCategory(for: transaction.merchant, details: transaction.details, defaults: defaults) {
                guard manual != transaction.category else { return nil }
                return CategoryReviewItem(transaction: transaction, suggestedCategory: manual,
                                          reason: L10n.text("Ранее вы выбрали другую категорию для этого продавца и типа операции."), fromAI: false)
            }
            if let evidence = Categorizer.evidence(merchant: transaction.merchant, details: transaction.details) {
                guard evidence.category != transaction.category else { return nil }
                return CategoryReviewItem(transaction: transaction, suggestedCategory: evidence.category, reason: evidence.reason, fromAI: false)
            }
            guard transaction.category == .other else { return nil }
            return CategoryReviewItem(transaction: transaction, suggestedCategory: nil,
                                      reason: L10n.text("Назначение платежа не удалось определить уверенно. Проверьте категорию или запустите AI-проверку."), fromAI: false)
        }.sorted { $0.transaction.date > $1.transaction.date }
    }

    /// Both clean AI results and user decisions are reusable only while the
    /// exact operation has not changed. Pending proposals need no repeat call.
    func transactionsForCategoryAudit(statementIDs: Set<String>? = nil) -> [Transaction] {
        let records = loadCategoryReviews()
        return loadAllTransactions().filter { transaction in
            if let statementIDs, !statementIDs.contains(transaction.id) { return false }
            if let record = records[transaction.id], record.snapshot.matches(transaction) { return false }
            if statementIDs != nil { return true }
            let knownCategory = LearnedCategoryRules.manualCategory(for: transaction.merchant, details: transaction.details, defaults: defaults)
                ?? Categorizer.evidence(merchant: transaction.merchant, details: transaction.details)?.category
            return knownCategory != transaction.category
        }.sorted { $0.date > $1.date }
    }

    @discardableResult
    func saveCategoryAssessments(_ assessments: [CategoryAuditAssessment]) -> Int {
        let transactions = Dictionary(loadAllTransactions().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var records = loadCategoryReviews()
        var saved = 0
        for item in assessments {
            guard let current = transactions[item.snapshot.id], item.snapshot.matches(current) else { continue }
            if let existing = records[current.id], existing.decidedByUser, existing.snapshot.matches(current) { continue }
            records[current.id] = CategoryReviewRecord(snapshot: item.snapshot, suggestedCategory: item.suggestedCategory,
                needsReview: item.needsReview || item.suggestedCategory != current.category, reason: item.reason,
                decidedByUser: false, date: Date())
            saved += 1
        }
        saveCategoryReviews(records)
        return saved
    }

    /// Only the category changes; amount, sign, date and original text survive.
    /// The snapshot prevents a stale AI card from overwriting a newer edit.
    @discardableResult
    func resolveCategoryReview(_ snapshot: CategoryReviewSnapshot, category: TxCategory, remember: Bool) -> Transaction? {
        guard let current = loadAllTransactions().first(where: { $0.id == snapshot.id }), snapshot.matches(current) else { return nil }
        let updated = current.withCategory(category)
        var records = loadCategoryReviews()
        records[current.id] = CategoryReviewRecord(snapshot: .init(updated), suggestedCategory: category,
            needsReview: false, reason: L10n.text("Подтверждено вами"), decidedByUser: true, date: Date())
        saveCategoryReviews(records)
        if remember {
            LearnedCategoryRules.confirm(merchant: current.merchant, details: current.details, category: category, defaults: defaults)
        }
        updateTransaction(updated, learnCategory: false)
        return updated
    }

    func loadAllTransactions() -> [Transaction] {
        if let cachedTransactions { return cachedTransactions }
        guard let data = defaults.data(forKey: allTransactionsKey),
              let items = try? JSONDecoder().decode([Transaction].self, from: data) else { return [] }

        // Categories are final after the AI review and must survive relaunches.
        cachedTransactions = items
        return items
    }

    /// Добавляет новые транзакции к накопленным (дедупликация по id)
    /// Возвращает весь накопленный список
    @discardableResult
    func mergeTransactions(_ newTxs: [Transaction]) -> [Transaction] {
        var existing = loadAllTransactions()
        var existingIDs = Set(existing.map { $0.id })
        let toAdd = newTxs.filter { $0.isValid && existingIDs.insert($0.id).inserted }
        existing.append(contentsOf: toAdd)
        existing.sort { $0.date > $1.date }
        cachedTransactions = existing
        if let data = try? JSONEncoder().encode(existing) {
            defaults.set(data, forKey: allTransactionsKey)
        }
        return existing
    }

    /// Replaces one persisted operation without changing its stable id.
    /// Manual category changes become merchant rules for future imports.
    @discardableResult
    func updateTransaction(
        _ updatedTransaction: Transaction,
        learnCategory: Bool = true
    ) -> [Transaction] {
        var transactions = loadAllTransactions()
        guard updatedTransaction.isValid else { return transactions }
        guard let index = transactions.firstIndex(where: { $0.id == updatedTransaction.id }) else {
            return transactions
        }
        let original = transactions[index]
        transactions[index] = updatedTransaction
        transactions.sort { $0.date > $1.date }
        cachedTransactions = transactions
        if let data = try? JSONEncoder().encode(transactions) {
            defaults.set(data, forKey: allTransactionsKey)
        }
        if learnCategory,
           original.category != updatedTransaction.category
            || original.merchant != updatedTransaction.merchant {
            LearnedCategoryRules.confirm(
                merchant: updatedTransaction.merchant,
                details: updatedTransaction.details,
                category: updatedTransaction.category,
                defaults: defaults
            )
        }
        recalculateAndSaveNet()
        NotificationCenter.default.post(name: .transactionsUpdated, object: updatedTransaction.id)
        return transactions
    }

    @discardableResult
    func applyTransactionCorrections(_ corrections: [String: (amount: Double, category: TxCategory)]) -> [Transaction] {
        let updated = loadAllTransactions().map { transaction in
            guard let correction = corrections[transaction.id], correction.amount.isFinite,
                  correction.amount != 0, abs(correction.amount) <= Transaction.maximumAmount else { return transaction }
            if correction.category != transaction.category {
                LearnedCategoryRules.learn(
                    merchant: transaction.merchant,
                    category: correction.category,
                    source: .aiSuggestion,
                    defaults: defaults
                )
            }
            return transaction.withCorrections(
                amount: correction.amount,
                category: correction.category
            )
        }.sorted { $0.date > $1.date }

        cachedTransactions = updated
        if let data = try? JSONEncoder().encode(updated) {
            defaults.set(data, forKey: allTransactionsKey)
        }
        recalculateAndSaveNet()
        NotificationCenter.default.post(name: .transactionsUpdated, object: nil)
        return updated
    }

    /// Сброс всех данных
    func clearAllTransactions() {
        cachedTransactions = []
        defaults.removeObject(forKey: categoryReviewsKey)
        defaults.removeObject(forKey: allTransactionsKey)
        defaults.removeObject(forKey: fingerprintsKey)
        defaults.removeObject(forKey: importedDaysKey)
        defaults.set(0.0, forKey: netSavingsKey)
        var participants = loadBattleParticipants()
        if let idx = participants.firstIndex(where: { $0.id == "me_local" }) {
            let goal = loadGoal()
            participants[idx].savedAmount = max(goal.savedAmount, 0)
            participants[idx].targetAmount = goal.targetAmount
            saveBattleParticipants(participants)
        }
        NotificationCenter.default.post(name: .pdfNetSavingsUpdated, object: nil)
    }

    // MARK: - Duplicate Detection

    /// Fingerprint = "minDate|maxDate|count"
    func makeFingerprint(_ transactions: [Transaction]) -> String {
        guard !transactions.isEmpty else { return "empty" }
        let sorted = transactions.sorted { $0.date < $1.date }
        let df = DateFormatter(); df.dateFormat = "dd.MM.yyyy"
        return "\(df.string(from: sorted.first!.date))|\(df.string(from: sorted.last!.date))|\(transactions.count)"
    }

    func isAlreadyImported(_ fingerprint: String) -> Bool {
        return loadFingerprints().contains(fingerprint)
    }

    /// Returns the first and last already imported day shared with the new
    /// statement. Every day between the earliest and latest transaction is
    /// treated as covered, including days without operations.
    func importedDateOverlap(
        for transactions: [Transaction]
    ) -> (from: Date, to: Date)? {
        let plan = prepareStatementImport(transactions)
        guard let first = plan.overlapFrom,
              let last = plan.overlapTo else { return nil }
        return (first, last)
    }

    /// Splits a statement by calendar coverage. Transactions from days already
    /// imported are removed, while transactions from genuinely new days remain.
    /// The returned `newDays` also includes covered days without transactions so
    /// they can be remembered when the plan is committed.
    func prepareStatementImport(_ transactions: [Transaction]) -> StatementImportPlan {
        guard let range = statementDateRange(for: transactions) else {
            return StatementImportPlan(
                newTransactions: [],
                statementFrom: nil,
                statementTo: nil,
                newDays: [],
                overlappingDays: [],
                skippedTransactionCount: 0
            )
        }

        let previouslyImported = loadImportedDayIDsIncludingLegacyFingerprints()
        let statementDays = dates(in: range)
        let overlappingDays = statementDays.filter {
            previouslyImported.contains(dayID(for: $0))
        }
        let newDays = statementDays.filter {
            !previouslyImported.contains(dayID(for: $0))
        }
        let newDayIDs = Set(newDays.map(dayID(for:)))
        let accepted = transactions.filter {
            newDayIDs.contains(dayID(for: $0.date))
        }

        return StatementImportPlan(
            newTransactions: accepted,
            statementFrom: range.lowerBound,
            statementTo: range.upperBound,
            newDays: newDays,
            overlappingDays: overlappingDays,
            skippedTransactionCount: transactions.count - accepted.count
        )
    }

    func markAsImported(_ fingerprint: String, transactions: [Transaction]) {
        var set = loadFingerprints()
        set.insert(fingerprint)
        defaults.set(Array(set), forKey: fingerprintsKey)

        guard let range = statementDateRange(for: transactions) else { return }
        var importedDays = loadImportedDayIDsIncludingLegacyFingerprints()
        importedDays.formUnion(dates(in: range).map(dayID(for:)))
        defaults.set(Array(importedDays).sorted(), forKey: importedDaysKey)
    }

    /// Commits the exact set of new calendar days from a previously prepared
    /// plan. Use this overload for partially overlapping statements.
    func markAsImported(_ fingerprint: String, plan: StatementImportPlan) {
        var fingerprints = loadFingerprints()
        fingerprints.insert(fingerprint)
        defaults.set(Array(fingerprints), forKey: fingerprintsKey)

        var importedDays = loadImportedDayIDsIncludingLegacyFingerprints()
        importedDays.formUnion(plan.newDays.map(dayID(for:)))
        defaults.set(Array(importedDays).sorted(), forKey: importedDaysKey)
    }

    private func loadFingerprints() -> Set<String> {
        Set(defaults.stringArray(forKey: fingerprintsKey) ?? [])
    }

    private func loadImportedDayIDsIncludingLegacyFingerprints() -> Set<String> {
        var importedDays = Set(
            defaults.stringArray(forKey: importedDaysKey) ?? []
        )
        let legacyFormatter = DateFormatter()
        legacyFormatter.calendar = statementCalendar
        legacyFormatter.locale = Locale(identifier: "en_US_POSIX")
        legacyFormatter.dateFormat = "dd.MM.yyyy"

        for fingerprint in loadFingerprints() {
            let parts = fingerprint.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count >= 2,
                  let from = legacyFormatter.date(from: String(parts[0])),
                  let to = legacyFormatter.date(from: String(parts[1])) else { continue }
            let start = statementCalendar.startOfDay(for: min(from, to))
            let end = statementCalendar.startOfDay(for: max(from, to))
            importedDays.formUnion(dates(in: start...end).map(dayID(for:)))
        }
        return importedDays
    }

    private var statementCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private func statementDateRange(
        for transactions: [Transaction]
    ) -> ClosedRange<Date>? {
        guard let minimum = transactions.map(\.date).min(),
              let maximum = transactions.map(\.date).max() else { return nil }
        let start = statementCalendar.startOfDay(for: minimum)
        let end = statementCalendar.startOfDay(for: maximum)
        return start...end
    }

    private func dates(in range: ClosedRange<Date>) -> [Date] {
        var result: [Date] = []
        var date = range.lowerBound
        // The cap protects local storage from a malformed date far in the past.
        while date <= range.upperBound, result.count < 5_000 {
            result.append(date)
            guard let next = statementCalendar.date(byAdding: .day, value: 1, to: date) else {
                break
            }
            date = next
        }
        return result
    }

    private func dayID(for date: Date) -> String {
        let values = statementCalendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            values.year ?? 0,
            values.month ?? 0,
            values.day ?? 0
        )
    }

    // MARK: - Net Savings

    /// Пересчитывает net по ВСЕМ накопленным транзакциям и сохраняет
    func recalculateAndSaveNet() {
        let all = loadAllTransactions()
        let income  = all.filter { $0.amount > 0 }.reduce(0.0) { $0 + $1.amount }
        let expense = all.filter { $0.amount < 0 }.reduce(0.0) { $0 + (-$1.amount) }
        let net = income - expense

        defaults.set(net, forKey: netSavingsKey)

        // Battle counts both sources: positive statement balance and money
        // entered manually (for example cash kept outside the bank statement).
        var participants = loadBattleParticipants()
        let myId = "me_local"
        let goal = loadGoal()
        let combinedSavings = loadCombinedSavings()
        if let idx = participants.firstIndex(where: { $0.id == myId }) {
            participants[idx].savedAmount = combinedSavings
            participants[idx].targetAmount = goal.targetAmount
        } else {
            participants.insert(
                BattleParticipant(id: myId, name: L10n.text("Я"), savedAmount: combinedSavings,
                                  targetAmount: goal.targetAmount, joinedAt: Date()),
                at: 0
            )
        }
        saveBattleParticipants(participants)
        NotificationCenter.default.post(name: .pdfNetSavingsUpdated, object: nil)
    }

    func loadPDFNetSavings() -> Double {
        defaults.double(forKey: netSavingsKey)
    }
}

// MARK: - Notification

extension Notification.Name {
    static let pdfNetSavingsUpdated = Notification.Name("pdfNetSavingsUpdated")
    static let transactionsUpdated = Notification.Name("finlit.transactions.updated")
}
