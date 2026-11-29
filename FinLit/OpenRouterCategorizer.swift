import Foundation

/// Sends parsed statement rows to the app's backend proxy.
/// The OpenRouter key must never be shipped inside the iOS app.
final class OpenRouterCategorizer {
    static let shared = OpenRouterCategorizer()

    /// Presentation only: keep original statement fields and saved history intact.
    nonisolated static func assistantDisplayText(_ text: String) -> String {
        let replacements = [
            (#"(?i)\bfinlit\b"#, "Tengely"),
            (#"(?i)(?:https?://)?(?:www\.)?kaspi\.kz/?"#, L10n.text("банковское приложение")),
            (#"(?i)(?:kaspi|каспи)\s*(?:red|ред|credit|кредит)"#, L10n.text("кредит или рассрочка")),
            (#"(?i)(?:kaspi|каспи)\s*(?:gold|голд)"#, L10n.text("карта")),
            (#"(?i)(?:kaspi|каспи)\s*(?:pay|пэй)"#, L10n.text("бизнес-счёт")),
            (#"(?i)(?:kaspi|каспи)\s*(?:bank|банк)"#, L10n.text("банк")),
            (#"(?i)kaspi|каспи"#, L10n.text("банк"))
        ]
        return replacements.reduce(text) { value, rule in
            value.replacingOccurrences(of: rule.0, with: rule.1, options: .regularExpression)
        }
    }

    private struct Request: Encodable {
        let transactions: [InputTransaction]
    }

    private struct ReviewRequest: Encodable {
        let message: String
        let history: [String]
        let analyticsContext: String
        let transactions: [InputTransaction]
    }

    private struct MissionRequest: Encodable {
        struct GoalPayload: Encodable {
            let title: String
            let targetAmount: Double
            let savedAmount: Double
        }

        let goal: GoalPayload
        let transactions: [InputTransaction]
    }

    private struct InputTransaction: Encodable {
        let id: String
        let date: String
        let amount: Double
        let merchant: String
        let details: String
        let currentCategory: String
        let categoryEvidence: String?
        let manualCategory: String?

        init(_ transaction: Transaction, formatter: ISO8601DateFormatter) {
            self.id = transaction.id
            self.date = formatter.string(from: transaction.date)
            self.amount = transaction.amount
            self.merchant = transaction.merchant
            self.details = transaction.details
            let manual = LearnedCategoryRules.manualCategory(for: transaction.merchant, details: transaction.details)
            let evidence = Categorizer.evidence(merchant: transaction.merchant, details: transaction.details)
            // Keep the actual stored category: chat review must be able to see
            // that an old shopping assignment still needs correction.
            self.currentCategory = transaction.category.aiCode
            self.categoryEvidence = evidence?.reason
            self.manualCategory = manual?.aiCode
        }
    }

    private struct Response: Decodable {
        let categories: [Category]
    }

    private struct Category: Decodable {
        let id: String
        let category: String
        let aiReviewed: Bool?
    }

    struct ReviewChange {
        let id: String
        let category: TxCategory
        let amount: Double
        let reason: String
    }

    struct ReviewResult {
        let reply: String
        let changes: [ReviewChange]
        let insight: AIChatInsight?

        init(reply: String, changes: [ReviewChange], insight: AIChatInsight? = nil) {
            self.reply = reply
            self.changes = changes
            self.insight = insight
        }
    }

    struct MissionSuggestion: Decodable {
        let kind: String
        let title: String
        let detail: String
        let target: Double
        let category: String
    }

    private struct MissionResponse: Decodable {
        let missions: [MissionSuggestion]
    }

    private struct ReviewResponse: Decodable {
        struct Change: Decodable {
            let id: String
            let category: String
            let amount: Double
            let reason: String
        }

        let reply: String
        let changes: [Change]
    }

    private let session: URLSession
    private let chatTokenProvider: () async throws -> String
    private let consentProvider: () -> Bool
    private let decoder = JSONDecoder()

    struct ChatUsage: Decodable {
        let limit: Int
        let usedTokens: Int
        let reservedTokens: Int
        let remainingTokens: Int
        let resetsAt: String
    }

    func chatUsage() async throws -> ChatUsage {
        try requireAIConsent()
        var request = URLRequest(url: try configuredEndpoint(path: "/api/chat-usage"))
        request.timeoutInterval = 25
        request.setValue("Bearer \(try await chatTokenProvider())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await dataWithAIConsent(for: request)
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw Self.serverError(data, status: response.statusCode) }
        return try decoder.decode(ChatUsage.self, from: data)
    }

    struct CategoryAuditRun {
        let checkedCount: Int
        let errorMessage: String?
    }

    struct SharedAIStatus: Decodable {
        let dailyLimit: Int
        let remainingRequests: Int
        let resetsAt: Date
        let availableAt: Date?
    }

    func sharedAIStatus() async throws -> SharedAIStatus {
        var request = URLRequest(url: try configuredEndpoint(path: "/api/ai-status"))
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw APIError.invalidResponse }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let dates = ISO8601DateFormatter()
            dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let value = try decoder.singleValueContainer().decode(String.self)
            guard let date = dates.date(from: value) else { throw APIError.invalidResponse }
            return date
        }
        return try decoder.decode(SharedAIStatus.self, from: data)
    }

    private struct CategoryAuditResponse: Decodable {
        struct Assessment: Decodable {
            let id: String
            let category: String
            let needsReview: Bool
            let uncertain: Bool?
            let reason: String
        }
        let assessments: [Assessment]
    }

    /// Save completed batches immediately. Cancellation or a later rate limit
    /// must never throw away the user's already received proposals.
    func auditCategories(
        _ transactions: [Transaction],
        onBatch: ([CategoryAuditAssessment]) -> Void,
        progress: ((Int, Int) -> Void)? = nil,
        onRequest: ((Int, Int) -> Void)? = nil,
        timeBudget: Duration? = .seconds(100)
    ) async throws -> CategoryAuditRun {
        try requireAIConsent()
        let clock = ContinuousClock()
        let deadline = timeBudget.map { clock.now + $0 }
        var checked = 0
        for start in stride(from: 0, to: transactions.count, by: 40) {
            try Task.checkCancellation()
            let batch = Array(transactions[start..<min(start + 40, transactions.count)])
            do {
                let remaining = deadline.map { clock.now.duration(to: $0) } ?? .seconds(45)
                guard remaining >= .seconds(5) else { throw URLError(.timedOut) }
                let timeout = min(remaining, .seconds(45))
                let endpoint = try configuredEndpoint(path: "/api/category-audit")
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(Request(transactions: Self.inputTransactions(batch)))
                onRequest?(start / 40 + 1, (transactions.count + 39) / 40)
                let (data, response) = try await dataWithAIConsent(for: request, deadline: timeout)
                guard let response = response as? HTTPURLResponse else { throw APIError.invalidResponse }
                guard (200..<300).contains(response.statusCode) else { throw Self.serverError(data, status: response.statusCode) }
                let decoded = try decoder.decode(CategoryAuditResponse.self, from: data)
                let byID = Dictionary(batch.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let grouped = Dictionary(grouping: decoded.assessments, by: \.id)
                let results = decoded.assessments.compactMap { item -> CategoryAuditAssessment? in
                    guard let original = byID[item.id], grouped[item.id]?.count == 1,
                          let proposed = TxCategory(aiCode: item.category) else { return nil }
                    let manual = LearnedCategoryRules.manualCategory(for: original.merchant, details: original.details)
                    let evidence = Categorizer.evidence(merchant: original.merchant, details: original.details)
                    let category = manual ?? evidence?.category ?? proposed
                    let reason = evidence != nil && category != proposed ? evidence!.reason : item.reason
                    let uncertain = manual == nil && evidence == nil && ((item.uncertain ?? item.needsReview) || category == .other)
                    return CategoryAuditAssessment(snapshot: .init(original), suggestedCategory: category,
                        needsReview: category != original.category || uncertain,
                        reason: Self.assistantDisplayText(reason.isEmpty ? L10n.text("Назначение платежа нужно уточнить у вас.") : String(reason.prefix(300))),
                        isUncertain: uncertain)
                }
                guard !results.isEmpty else { throw APIError.invalidResponse }
                try Task.checkCancellation()
                onBatch(results)
                checked += results.count
                progress?(checked, transactions.count)
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                let timedOut = (error as? URLError)?.code == .timedOut
                if checked == 0 && !timedOut { throw error }
                let message = timedOut ? L10n.text("AI не успел ответить. Уже полученные категории сохранены.") : error.localizedDescription
                return CategoryAuditRun(checkedCount: checked, errorMessage: message)
            }
        }
        return CategoryAuditRun(checkedCount: checked, errorMessage: nil)
    }

    init(session: URLSession = .shared, chatTokenProvider: @escaping () async throws -> String = { try await AnonymousAIIdentity.shared.token() }, consentProvider: @escaping () -> Bool = { AIPrivacyPreferences().isAllowed }) {
        self.session = session
        self.chatTokenProvider = chatTokenProvider
        self.consentProvider = consentProvider
    }

    private func requireAIConsent() throws {
        guard consentProvider() else { throw APIError.aiConsentRequired }
    }

    private func dataWithAIConsent(for request: URLRequest, deadline: Duration? = nil) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        try requireAIConsent()
        var request = request
        request.setValue(AIPrivacyPreferences.version, forHTTPHeaderField: "X-Tengely-AI-Consent")
        request.setValue(L10n.language.rawValue, forHTTPHeaderField: "X-Tengely-Language")
        guard let deadline else { return try await session.data(for: request) }
        let authorizedRequest = request
        let session = self.session
        return try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask { try await session.data(for: authorizedRequest) }
            group.addTask {
                try await Task.sleep(for: deadline)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let response = try await group.next() else { throw CancellationError() }
            return response
        }
    }

    func cancelAIRequests() {
        let host = (try? configuredEndpoint(path: "/health"))?.host
        session.getAllTasks { tasks in
            tasks.filter { $0.originalRequest?.url?.host == host }.forEach { $0.cancel() }
        }
    }

    /// Sends every locally categorized row to AI for a second-pass review.
    /// Missing or invalid assignments stay with the local category at the call site.
    func categorize(
        _ transactions: [Transaction],
        progress: ((Int, Int) -> Void)? = nil
    ) async throws -> [String: TxCategory] {
        guard !transactions.isEmpty else { return [:] }
        try requireAIConsent()

        // Keep requests small enough for the free endpoint and for long merchant names.
        let chunkSize = 80
        var result: [String: TxCategory] = [:]
        var lastError: Error?
        var start = 0
        while start < transactions.count {
            try Task.checkCancellation()
            if !consentProvider() { lastError = APIError.aiConsentRequired; break }
            let end = min(start + chunkSize, transactions.count)
            let batch = Array(transactions[start..<end])
            do {
                let categories = try await categorizeBatch(batch)
                result.merge(categories) { _, new in new }
            } catch {
                if Task.isCancelled { throw CancellationError() }
                // A long annual statement should keep successful batches even if
                // one free-model request is temporarily rate-limited.
                lastError = error
                if case APIError.aiConsentRequired = error { break }
                if case APIError.server(let status, _) = error, [401, 403, 429].contains(status) || status >= 500 { break }
                if error is DecodingError { break }
                if let network = error as? URLError,
                   [.notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost].contains(network.code) { break }
            }
            start = end
            progress?(start, transactions.count)
        }
        if result.isEmpty, let lastError { throw lastError }
        return result
    }

    func review(
        message: String,
        history: [AIChatMessage],
        transactions: [Transaction]
    ) async throws -> ReviewResult {
        if Self.isCapabilitiesQuestion(message) {
            return ReviewResult(
                reply: Self.capabilitiesReply,
                changes: []
            )
        }
        if let result = Self.quickAnswer(message: message, transactions: transactions) { return result }
        try requireAIConsent()
        let candidates = Self.reviewCandidates(
            for: message,
            history: history,
            in: transactions
        )
        guard !candidates.isEmpty else {
            return ReviewResult(
                reply: L10n.text("Сначала загрузите выписку — тогда я смогу найти и проверить операцию."),
                changes: []
            )
        }

        let endpoint = try configuredEndpoint(path: "/api/chat")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(try await chatTokenProvider())", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            ReviewRequest(
                message: message,
                history: history.suffix(8).map { item in
                    "\(item.role == .user ? "Пользователь" : "AI"): \(item.text)"
                },
                analyticsContext: Self.analyticsContext(
                    for: message,
                    in: transactions
                ),
                transactions: Self.inputTransactions(candidates)
            )
        )

        let (data, response) = try await dataWithAIConsent(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.serverError(data, status: httpResponse.statusCode)
        }

        let result = try decoder.decode(ReviewResponse.self, from: data)
        let changes = result.changes.compactMap { change -> ReviewChange? in
            guard let category = TxCategory(aiCode: change.category) else { return nil }
            return ReviewChange(
                id: change.id,
                category: category,
                amount: change.amount,
                reason: change.reason
            )
        }
        return ReviewResult(reply: result.reply, changes: changes)
    }

    func generateWeeklyMissions(
        transactions: [Transaction],
        goal: Goal
    ) async throws -> [MissionSuggestion] {
        guard !transactions.isEmpty else { return [] }
        try requireAIConsent()

        // A representative recent window keeps the prompt small while retaining
        // enough category and income context for realistic weekly targets.
        let candidates = transactions
            .sorted { $0.date > $1.date }
            .prefix(100)
        let endpoint = try configuredEndpoint(path: "/api/missions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            MissionRequest(
                goal: .init(
                    title: goal.title,
                    targetAmount: goal.targetAmount,
                    savedAmount: goal.savedAmount
                ),
                transactions: Self.inputTransactions(Array(candidates))
            )
        )

        let (data, response) = try await dataWithAIConsent(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.serverError(data, status: httpResponse.statusCode)
        }
        return try decoder.decode(MissionResponse.self, from: data).missions
    }

    private static func reviewCandidates(
        for message: String,
        history: [AIChatMessage],
        in transactions: [Transaction]
    ) -> [Transaction] {
        guard transactions.count > 120 else { return transactions }
        // Short follow-ups such as "да, исправь её" need names and amounts from
        // the recent conversation to keep the referenced row in the AI request.
        let searchContext = ([message] + history.suffix(6).map(\.text))
            .joined(separator: " ")
        let queryStems = meaningfulStems(in: searchContext)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd MM yyyy"
        let ranked = transactions.map { transaction -> (Transaction, Int) in
            let haystack = "\(transaction.merchant) \(transaction.details) \(transaction.amount) \(dateFormatter.string(from: transaction.date))"
            let stems = allStems(in: haystack)
            let score = queryStems.reduce(0) { $0 + (stems.contains($1) ? 1 : 0) }
            return (transaction, score)
        }
        let matches = ranked.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
        var selected = Array(matches.prefix(120))
        let selectedIDs = Set(selected.map(\.id))
        selected.append(contentsOf: transactions
            .filter { !selectedIDs.contains($0.id) }
            .sorted { $0.date > $1.date }
            .prefix(120 - selected.count))
        return selected
    }

    private static var capabilitiesReply: String { L10n.text("Кнопки под чатом помогут без ожидания посмотреть переводы человеку, расходы по категории и обзор за месяц. Нажмите «Проверить», чтобы найти ошибки в категориях с AI или исправить операцию вручную. Любое предложенное исправление можно проверить перед применением. Можно и просто написать: «Сколько я перевёл Даниялу за сентябрь?»") }

    private static func quickAnswer(message: String, transactions: [Transaction]) -> ReviewResult? {
        let lower = message.lowercased().replacingOccurrences(of: "ё", with: "е")
        guard !["исправ", "помен", "проверь", "правильн", "неверн", "сравн", "почему", "тестер", "correct", "change", "check", "review", "wrong", "compare", "why", "tester"].contains(where: lower.contains),
              ["сколько", "потрат", "расход", "перевел", "скинул", "перевод", "обзор", "баланс", "how much", "spent", "expenses", "transfer", "overview", "balance", "income", "received", "sent"].contains(where: lower.contains) else { return nil }
        // Leave non-calendar or incomplete date expressions to clarification in the free-form chat.
        if ["недел", "сегодня", "вчера", "дней", "дня", "дней", "числа", "week", "today", "yesterday", "days"].contains(where: lower.contains)
            || lower.range(of: #"\d{1,2}[./]\d{1,2}"#, options: .regularExpression) != nil { return nil }
        let numbers = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        if numbers.contains(where: { $0.count != 4 || !$0.hasPrefix("20") }) { return nil }
        let periodRows = transactionsInRequestedPeriod(message, transactions: transactions)
        let incoming = ["мне", "получ", "кто", " от ", "received", "to me", "paid me", " from "].contains(where: lower.contains)
        let outgoing = ["я перев", "я скин", "я отпра", "мои перев", "кому", "i transfer", "i sent", "my transfer", "did i send"].contains(where: lower.contains)
        let direction: AssistantAnalytics.Direction = incoming ? .incoming : .outgoing
        let queryStems = meaningfulStems(in: message)
        let transferIntent = ["перев", "скин", "отправ", "transfer", "sent", "send", "paid me"].contains(where: lower.contains) || lower.contains("получ") && lower.contains("от ") || lower.contains("received") && lower.contains("from ")
        let unresolvedReply = L10n.text("Не удалось однозначно выбрать человека или магазин. Нажмите «Переводы» или «Расходы» под чатом и выберите нужный вариант. Общую сумму вместо нужной операции я не подставляю.")
        if transferIntent, lower.range(of: #"(?:перевел|скинул|отправил)\s+(?!мне\b|кому\b|куда\b|всем\b|всего\b|за\b|на\b)[\p{L}]{2,3}\b"#, options: .regularExpression) != nil {
            return ReviewResult(reply: unresolvedReply, changes: [])
        }
        let residual = queryStems.filter { Int($0) == nil }
        if transferIntent && !incoming && !outgoing {
            return ReviewResult(reply: L10n.text("Посмотреть ваши исходящие переводы или поступления от другого человека? Выберите направление кнопкой «Переводы» под чатом."), changes: [])
        }
        let merchantMatches = Dictionary(grouping: transactions.filter { $0.amount < 0 }, by: { AssistantAnalytics.merchantKey($0.merchant) })
            .compactMap { key, rows -> (String, String)? in
                guard let name = rows.first?.merchant, !allStems(in: name).intersection(queryStems).isEmpty else { return nil }
                return (key, name)
            }
        let people = AssistantAnalytics.people(in: transactions, direction: direction)
        let matches = people.filter { !allStems(in: $0.name).intersection(queryStems).isEmpty }
        let query: AssistantAnalytics.Query
        if transferIntent, matches.count == 1, let person = matches.first {
            query = .person(key: person.key, name: person.name, direction: direction)
        } else if transferIntent, matches.count > 1 {
            return ReviewResult(reply: L10n.text("В выписках несколько подходящих людей: {0}. Нажмите «Переводы» под чатом и выберите нужного человека.", String(describing: matches.prefix(6).map(\.name).joined(separator: ", "))), changes: [])
        } else if let category = requestedCategory(in: message), category != .transfers {
            query = .category(category)
        } else if !transferIntent && merchantMatches.count == 1, let merchant = merchantMatches.first {
            query = .merchant(key: merchant.0, name: merchant.1)
        } else if !residual.isEmpty {
            return ReviewResult(reply: unresolvedReply, changes: [])
        } else if transferIntent && ["всего", "кому", "кто", "total", "everyone", "all transfers", "who"].contains(where: lower.contains) {
            query = .transfers(direction)
        } else if ["обзор", "баланс", "на что", "больше всего", "overview", "balance"].contains(where: lower.contains) {
            query = .overview
        } else if !transferIntent && ["потрат", "расход", "spent", "expenses", "spending"].contains(where: lower.contains) {
            query = .expenses
        } else if !transferIntent && ["получ", "доход", "поступ", "received", "income"].contains(where: lower.contains) {
            query = .income
        } else {
            // Unknown names need clarification from the AI instead of returning a total for everybody.
            return nil
        }
        let result = AssistantAnalytics.answer(query: query, period: .all, transactions: periodRows)
        let date = DateFormatter()
        date.locale = L10n.locale
        date.dateFormat = "dd.MM.yyyy"
        let period = [periodRows.map(\.date).min(), periodRows.map(\.date).max()].compactMap { $0 }.map(date.string).joined(separator: "–")
        let insight = AIChatInsight(title: result.insight.title, amount: result.insight.amount,
                                    subtitle: L10n.text("{0} · по загруженным операциям", String(describing: period.isEmpty ? L10n.text("За выбранный период") : period)), lines: result.insight.lines)
        return ReviewResult(reply: "\(insight.title). \(insight.subtitle): \(AssistantAnalytics.money(insight.amount)).\n\(insight.lines.joined(separator: "\n"))", changes: [], insight: insight)
    }

    private static func isCapabilitiesQuestion(_ message: String) -> Bool {
        let value = message.lowercased()
        return value.contains("что ты умеешь")
            || value.contains("what can you do")
            || value.contains("how can you help")
            || value.contains("your features")
            || value.contains("что умеешь")
            || value.contains("твои возможности")
            || value.contains("как ты можешь помочь")
    }

    /// Produces authoritative totals locally. The language model only explains
    /// these facts and never has to add hundreds of statement rows itself.
    private static func analyticsContext(
        for message: String,
        in transactions: [Transaction]
    ) -> String {
        let periodRows = transactionsInRequestedPeriod(message, transactions: transactions)
        let queryStems = meaningfulStems(in: message)
        let category = requestedCategory(in: message)

        let stemMatches: [(stem: String, rows: [Transaction])] = queryStems.compactMap { stem in
            let rows = periodRows.filter { transaction in
                allStems(in: "\(transaction.merchant) \(transaction.details)").contains(stem)
            }
            return rows.isEmpty ? nil : (stem, rows)
        }
        let entityMatch = stemMatches.min { lhs, rhs in lhs.rows.count < rhs.rows.count }

        var focused = entityMatch?.rows ?? periodRows
        if let category {
            focused = focused.filter { $0.category == category }
        }
        let outgoing = focused.filter { $0.amount < 0 }.reduce(0.0) { $0 + abs($1.amount) }
        let incoming = focused.filter { $0.amount > 0 }.reduce(0.0) { $0 + $1.amount }
        let periodOutgoing = periodRows.filter { $0.amount < 0 }.reduce(0.0) { $0 + abs($1.amount) }
        let periodIncoming = periodRows.filter { $0.amount > 0 }.reduce(0.0) { $0 + $1.amount }
        let categories = Dictionary(grouping: periodRows.filter { $0.amount < 0 }, by: \.category)
            .mapValues { rows in rows.reduce(0.0) { $0 + abs($1.amount) } }
            .sorted { $0.value > $1.value }
            .map { "\($0.key.displayName)=\(moneyNumber($0.value))" }
            .joined(separator: ", ")
        let monthlySummary = monthlyTotals(in: transactions)
        let recurringSummary = recurringPaymentFacts(in: transactions)
        let dateFormatter = DateFormatter()
        dateFormatter.locale = L10n.locale
        dateFormatter.dateFormat = "dd.MM.yyyy"
        let sortedDates = periodRows.map(\.date).sorted()
        let periodText: String
        if let first = sortedDates.first, let last = sortedDates.last {
            periodText = "\(dateFormatter.string(from: first))–\(dateFormatter.string(from: last))"
        } else {
            periodText = "нет подходящих дат"
        }
        let focusName = entityMatch?.rows.first?.merchant
            ?? category?.displayName
            ?? "все подходящие операции"
        return [
            "ЛОКАЛЬНО РАССЧИТАННЫЕ ТОЧНЫЕ ФАКТЫ (считать заново не нужно):",
            "Период: \(periodText). Операций в периоде: \(periodRows.count).",
            "За период: исходящие \(moneyNumber(periodOutgoing)) ₸, входящие \(moneyNumber(periodIncoming)) ₸, чистый результат \(moneyNumber(periodIncoming - periodOutgoing)) ₸.",
            "Фокус запроса: \(focusName). Найдено операций: \(focused.count). Исходящие: \(moneyNumber(outgoing)) ₸. Входящие: \(moneyNumber(incoming)) ₸.",
            "Расходы по категориям: \(categories.isEmpty ? "нет" : categories).",
            "Месячные итоги: \(monthlySummary.isEmpty ? "нет" : monthlySummary).",
            "Вероятные регулярные платежи: \(recurringSummary.isEmpty ? "не найдены" : recurringSummary).",
        ].joined(separator: "\n")
    }

    private static func monthlyTotals(in transactions: [Transaction]) -> String {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: transactions) { transaction -> String in
            let values = calendar.dateComponents([.year, .month], from: transaction.date)
            return String(format: "%04d-%02d", values.year ?? 0, values.month ?? 0)
        }
        return grouped.map { key, rows -> (String, String) in
            let outgoing = rows.filter { $0.amount < 0 }.reduce(0.0) { $0 + abs($1.amount) }
            let incoming = rows.filter { $0.amount > 0 }.reduce(0.0) { $0 + $1.amount }
            return (key, "\(key): доходы \(moneyNumber(incoming)) ₸, расходы \(moneyNumber(outgoing)) ₸, баланс \(moneyNumber(incoming - outgoing)) ₸")
        }
        .sorted { $0.0 > $1.0 }
        .prefix(12)
        .map(\.1)
        .joined(separator: "; ")
    }

    private static func recurringPaymentFacts(in transactions: [Transaction]) -> String {
        let ignored: Set<TxCategory> = [.transfers, .internalTransfers, .cashWithdrawals]
        let expenses = transactions.filter { $0.amount < 0 && !ignored.contains($0.category) }
        let grouped = Dictionary(grouping: expenses) { transaction in
            transaction.merchant.lowercased()
                .folding(options: [.diacriticInsensitive], locale: L10n.locale)
                .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let calendar = Calendar.current
        return grouped.compactMap { _, rows -> (Double, String)? in
            guard rows.count >= 2, let sample = rows.first else { return nil }
            let months = Set(rows.map {
                let values = calendar.dateComponents([.year, .month], from: $0.date)
                return "\(values.year ?? 0)-\(values.month ?? 0)"
            })
            guard months.count >= 2 else { return nil }
            let amounts = rows.map { abs($0.amount) }
            let average = amounts.reduce(0, +) / Double(amounts.count)
            let spread = (amounts.max() ?? average) - (amounts.min() ?? average)
            guard spread <= max(average * 0.25, 1_000) else { return nil }
            return (
                average * Double(rows.count),
                "\(sample.merchant): \(rows.count) платежа, обычно \(moneyNumber(average)) ₸, категория \(sample.category.displayName)"
            )
        }
        .sorted { $0.0 > $1.0 }
        .prefix(8)
        .map(\.1)
        .joined(separator: "; ")
    }

    private static func transactionsInRequestedPeriod(
        _ message: String,
        transactions: [Transaction]
    ) -> [Transaction] {
        let lower = message.lowercased()
        let calendar = Calendar.current
        let now = Date()
        let explicitYear = lower.range(of: #"\b20\d{2}\b"#, options: .regularExpression)
            .flatMap { Int(lower[$0]) }
        if (lower.contains("прошл") && lower.contains("месяц") || lower.contains("last month") || lower.contains("previous month")),
           let previous = calendar.date(byAdding: .month, value: -1, to: now),
           let interval = calendar.dateInterval(of: .month, for: previous) {
            return transactions.filter { interval.containsTransactionDate($0.date) }
        }
        if (lower.contains("этот месяц") || lower.contains("текущ") && lower.contains("месяц") || lower.contains("this month") || lower.contains("current month")),
           let interval = calendar.dateInterval(of: .month, for: now) {
            return transactions.filter { interval.containsTransactionDate($0.date) }
        }

        let months: [(String, Int)] = [
            ("январ", 1), ("феврал", 2), ("март", 3), ("апрел", 4),
            ("мая", 5), ("май", 5), ("июн", 6), ("июл", 7),
            ("август", 8), ("сентябр", 9), ("октябр", 10),
            ("ноябр", 11), ("декабр", 12),
            ("january", 1), ("february", 2), ("march", 3), ("april", 4),
            ("may", 5), ("june", 6), ("july", 7), ("august", 8),
            ("september", 9), ("october", 10), ("november", 11), ("december", 12),
        ]
        guard let month = months.first(where: { lower.contains($0.0) })?.1 else {
            if let explicitYear {
                return transactions.filter { calendar.component(.year, from: $0.date) == explicitYear }
            }
            if lower.contains("год") && (lower.contains("прошл") || lower.contains("текущ") || lower.contains("этот")) || ["last year", "this year", "current year", "previous year"].contains(where: lower.contains) {
                let year = calendar.component(.year, from: now) - (lower.contains("прошл") || lower.contains("last year") || lower.contains("previous year") ? 1 : 0)
                return transactions.filter { calendar.component(.year, from: $0.date) == year }
            }
            return transactions
        }
        let year = explicitYear ?? transactions
            .filter { calendar.component(.month, from: $0.date) == month }
            .map { calendar.component(.year, from: $0.date) }
            .max()
        guard let year else { return [] }
        return transactions.filter {
            calendar.component(.month, from: $0.date) == month
                && calendar.component(.year, from: $0.date) == year
        }
    }

    private static func requestedCategory(in message: String) -> TxCategory? {
        let lower = message.lowercased()
        let english: [(TxCategory, [String])] = [
            (.food, ["groceries", "supermarket"]), (.cafes, ["dining", "restaurant", "food delivery", "cafe"]),
            (.transport, ["transport", "taxi", "bus fare"]), (.entertainment, ["entertainment", "cinema", "games"]),
            (.health, ["health", "pharmacy", "doctor"]), (.education, ["education", "tuition", "course"]),
            (.utilities, ["utilities", "mobile", "internet"]), (.subscriptions, ["subscription"]),
            (.shopping, ["shopping"]), (.loans, ["loan", "debt"]), (.taxes, ["taxes", "fines"]),
            (.cashWithdrawals, ["cash withdrawal"]), (.internalTransfers, ["internal transfer"]), (.transfers, ["transfer"]),
        ]
        if let category = english.first(where: { $0.1.contains(where: lower.contains) })?.0 { return category }
        let mappings: [(TxCategory, [String])] = [
            (.food, ["продукт", "супермаркет"]),
            (.cafes, ["кафе", "ресторан", "доставк", "еду", "еда"]),
            (.transport, ["такси", "транспорт", "автобус"]),
            (.entertainment, ["развлеч", "кино", "игр"]),
            (.health, ["здоров", "аптек", "врач"]),
            (.education, ["образован", "обучен", "курс"]),
            (.utilities, ["коммун", "интернет", "связь"]),
            (.subscriptions, ["подписк"]),
            (.shopping, ["покупк", "магазин"]),
            (.loans, ["кредит", "займ", "долг"]),
            (.taxes, ["налог", "штраф"]),
            (.cashWithdrawals, ["снял", "снятие", "наличн"]),
            (.transfers, ["перевел", "перевёл", "перевод"]),
        ]
        return mappings.first { item in item.1.contains { lower.contains($0) } }?.0
    }

    private static func meaningfulStems(in text: String) -> Set<String> {
        let ignored: Set<String> = [
            "much", "have", "what", "which", "where", "when", "total", "trans", "spent", "spend", "money", "amoun", "payme", "incom", "expen", "recei", "sent", "show", "find", "month", "year", "last", "this", "from", "with", "into", "about", "pleas", "curre", "janua", "febru", "march", "april", "june", "july", "augus", "septe", "octob", "novem", "decem",
            "сколь", "всего", "пере", "перев", "отпра", "потра", "запла",
            "получ", "трат", "опера", "деньг", "сумм", "тенге", "месяц",
            "недел", "покаж", "найди", "какие", "какой", "было", "этому",
            "этого", "куда", "когда", "катег", "через", "между", "прошл",
            "текущ", "напри", "пожал", "можеш", "сентя", "октяб", "ноябр",
            "декаб", "январ", "февра", "апрел", "авгус",
            "март", "время", "вообщ", "расхо", "доход", "поступ", "итого", "посмо", "моих", "общая", "трачу", "траты", "денег", "больш",
        ]
        return Set(allStems(in: text).filter { !ignored.contains($0) })
    }

    private static func allStems(in text: String) -> Set<String> {
        Set(text.lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 }
            .map { String($0.prefix(5)) })
    }

    private static func moneyNumber(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private func categorizeBatch(_ transactions: [Transaction]) async throws -> [String: TxCategory] {
        guard !transactions.isEmpty else { return [:] }

        let endpoint = try configuredEndpoint(path: "/api/categorize")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Request(transactions: Self.inputTransactions(transactions))
        )

        let (data, response) = try await dataWithAIConsent(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.serverError(data, status: httpResponse.statusCode)
        }

        let result = try decoder.decode(Response.self, from: data)
        let decisions = result.categories.reduce(into: [String: TxCategory]()) { output, item in
            if item.aiReviewed != false, let category = TxCategory(aiCode: item.category) { output[item.id] = category }
        }
        return transactions.reduce(into: [:]) { output, transaction in
            guard let decision = decisions[transaction.id] else { return }
            output[transaction.id] = Categorizer.finalCategory(for: transaction, aiCategory: decision)
        }
    }

    private func configuredEndpoint(path: String) throws -> URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "AI_API_BASE_URL") as? String
        let baseURL = (raw?.isEmpty == false && raw != "$(AI_API_BASE_URL)")
            ? raw!
            : "http://127.0.0.1:8787"
        let normalized = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: normalized + path) else {
            throw APIError.invalidURL
        }
        return url
    }

    private static func inputTransactions(_ transactions: [Transaction]) -> [InputTransaction] {
        let formatter = ISO8601DateFormatter()
        return transactions.map { InputTransaction($0, formatter: formatter) }
    }

    enum APIError: LocalizedError {
        case invalidURL
        case invalidResponse
        case server(Int, String)
        case dailyChatLimit(String)
        case aiConsentRequired

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return L10n.text("Неверный адрес AI-сервера")
            case .invalidResponse:
                return L10n.text("AI-сервер вернул неверный ответ")
            case .server(_, let message):
                return message
            case .dailyChatLimit(let message):
                return message
            case .aiConsentRequired:
                return L10n.text("Обработка с AI выключена. Разрешите отправку данных в настройках конфиденциальности или используйте локальные функции.")
            }
        }
    }

    private static func serverError(_ data: Data, status: Int) -> APIError {
        struct Envelope: Decodable { let error: String?; let message: String?; let code: String? }
        let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        if envelope?.code == "DAILY_CHAT_LIMIT" {
            return .dailyChatLimit(envelope?.error ?? L10n.text("Дневной лимит AI-чата исчерпан. Он обновится в 00:00 по времени Алматы."))
        }
        if status == 429 {
            return .server(status, L10n.text("Общий лимит AI временно занят. В Настройках → Лимиты AI можно проверить доступность."))
        }
        return .server(status, envelope?.error ?? envelope?.message ?? L10n.text("AI-сервер вернул ошибку HTTP {0}", String(describing: status)))
    }
}
