// AnalyticsViewController.swift
import UIKit
import MobileCoreServices
import UniformTypeIdentifiers

final class AnalyticsViewController: UIViewController,
                                     UITableViewDataSource,
                                     UITableViewDelegate,
                                     UIDocumentPickerDelegate {

    // Все накопленные транзакции (из всех загруженных выписок)
    private var allTransactions: [Transaction] = []
    private var expenseTotals: [(TxCategory, Double)] = []
    private var incomeTotals:  [(TxCategory, Double)] = []

    private var totalIncome:  Double = 0
    private var totalExpense: Double = 0
    private var netSavings:   Double = 0
    private(set) var isImporting = false

    // MARK: - UI

    private let importButton  = UIButton(type: .system)
    private let resetButton   = UIButton(type: .system)
    private let categoryReviewButton = UIButton(type: .system)
    private let progressOverlay = ImportProgressView()
    private let header = UIView()
    private let summaryCard   = UIView()
    private let incomeRow     = SummaryRow(icon: "arrow.down", color: .systemGreen, title: L10n.text("Доходы"))
    private let expenseRow    = SummaryRow(icon: "arrow.up", color: .systemRed, title: L10n.text("Расходы"))
    private let netRow        = SummaryRow(icon: "chart.line.uptrend.xyaxis", color: FinLitTheme.accent, title: L10n.text("Баланс"))
    private let statLabel     = UILabel()   // сколько выписок загружено
    private let battleBanner  = UIView()
    private let battleLabel   = UILabel()
    private let tableView     = UITableView(frame: .zero, style: .insetGrouped)

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FinLitTheme.background
        title = L10n.text("Аналитика")
        let aiButton = UIButton(type: .system)
        aiButton.setImage(UIImage(systemName: "sparkles"), for: .normal)
        aiButton.tintColor = FinLitTheme.accent
        aiButton.backgroundColor = FinLitTheme.accentSoft
        aiButton.layer.cornerRadius = 18
        aiButton.layer.cornerCurve = .continuous
        aiButton.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        aiButton.addTarget(self, action: #selector(openAIChat), for: .touchUpInside)
        let aiItem = UIBarButtonItem(customView: aiButton)
        aiItem.accessibilityLabel = L10n.text("AI-помощник")

        let toolsButton = UIButton(type: .system)
        toolsButton.setImage(UIImage(systemName: "calendar.badge.clock"), for: .normal)
        toolsButton.tintColor = .systemPurple
        toolsButton.backgroundColor = UIColor.systemPurple.withAlphaComponent(0.12)
        toolsButton.layer.cornerRadius = 18
        toolsButton.layer.cornerCurve = .continuous
        toolsButton.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        toolsButton.addTarget(self, action: #selector(openFinancialTools), for: .touchUpInside)
        let toolsItem = UIBarButtonItem(customView: toolsButton)
        toolsItem.accessibilityLabel = L10n.text("Финансовые инструменты")
        navigationItem.rightBarButtonItems = [aiItem, toolsItem]
        var reviewConfiguration = UIButton.Configuration.tinted()
        reviewConfiguration.title = L10n.text("Проверка")
        reviewConfiguration.image = UIImage(systemName: "checkmark.shield")
        reviewConfiguration.imagePadding = 6
        reviewConfiguration.baseForegroundColor = FinLitTheme.accent
        reviewConfiguration.cornerStyle = .capsule
        reviewConfiguration.contentInsets = .init(top: 8, leading: 10, bottom: 8, trailing: 10)
        reviewConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes; result.font = .systemFont(ofSize: 13, weight: .semibold); return result
        }
        categoryReviewButton.configuration = reviewConfiguration
        categoryReviewButton.addTarget(self, action: #selector(openCategoryReview), for: .touchUpInside)
        navigationItem.leftBarButtonItem = UIBarButtonItem(customView: categoryReviewButton)
        setupUI()
        loadAndRender()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadAndRender()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tableView.fitTableHeader(header)
    }

    // MARK: - Setup

    private func setupUI() {
        // Import button
        importButton.translatesAutoresizingMaskIntoConstraints = false
        FinLitTheme.configurePrimaryButton(
            importButton,
            title: L10n.text("Добавить выписку"),
            image: "doc.badge.arrow.up"
        )
        importButton.addTarget(self, action: #selector(importPDF), for: .touchUpInside)

        // Reset button
        resetButton.translatesAutoresizingMaskIntoConstraints = false
        var resetConfiguration = UIButton.Configuration.gray()
        resetConfiguration.image = UIImage(systemName: "trash")
        resetConfiguration.baseForegroundColor = .systemRed
        resetConfiguration.cornerStyle = .capsule
        resetConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 11, bottom: 7, trailing: 11)
        resetButton.configuration = resetConfiguration
        resetButton.accessibilityLabel = L10n.text("Удалить загруженные выписки")
        resetButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        resetButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        resetButton.addTarget(self, action: #selector(didTapReset), for: .touchUpInside)

        // Stat label
        statLabel.translatesAutoresizingMaskIntoConstraints = false
        statLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statLabel.numberOfLines = 2
        statLabel.textColor = .secondaryLabel
        statLabel.textAlignment = .left

        // Summary card
        summaryCard.translatesAutoresizingMaskIntoConstraints = false
        FinLitTheme.styleCard(summaryCard, radius: 24)

        for row in [incomeRow, expenseRow, netRow] {
            row.translatesAutoresizingMaskIntoConstraints = false
            summaryCard.addSubview(row)
        }

        // Battle banner
        battleBanner.translatesAutoresizingMaskIntoConstraints = false
        battleBanner.layer.cornerRadius = 18
        battleBanner.layer.cornerCurve = .continuous
        battleBanner.isHidden = true

        battleLabel.translatesAutoresizingMaskIntoConstraints = false
        battleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        battleLabel.textColor = .white
        battleLabel.textAlignment = .center
        battleLabel.numberOfLines = 2
        battleBanner.addSubview(battleLabel)

        // Table
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate   = self
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.register(AnalyticsCategoryCell.self, forCellReuseIdentifier: "AnalyticsCategory")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 88

        [importButton, resetButton, statLabel, summaryCard, battleBanner].forEach(header.addSubview)
        view.addSubview(tableView)
        let column = view.contentColumn(in: view.safeAreaLayoutGuide)

        NSLayoutConstraint.activate([
            importButton.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            importButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            importButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            statLabel.topAnchor.constraint(equalTo: importButton.bottomAnchor, constant: 13),
            statLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            statLabel.trailingAnchor.constraint(lessThanOrEqualTo: resetButton.leadingAnchor, constant: -10),
            statLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            resetButton.centerYAnchor.constraint(equalTo: statLabel.centerYAnchor),
            resetButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            resetButton.widthAnchor.constraint(equalToConstant: 44),
            resetButton.heightAnchor.constraint(equalToConstant: 44),

            summaryCard.topAnchor.constraint(equalTo: statLabel.bottomAnchor, constant: 14),
            summaryCard.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            summaryCard.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            incomeRow.topAnchor.constraint(equalTo: summaryCard.topAnchor, constant: 12),
            incomeRow.leadingAnchor.constraint(equalTo: summaryCard.leadingAnchor, constant: 12),
            incomeRow.trailingAnchor.constraint(equalTo: summaryCard.trailingAnchor, constant: -12),

            expenseRow.topAnchor.constraint(equalTo: incomeRow.bottomAnchor, constant: 8),
            expenseRow.leadingAnchor.constraint(equalTo: summaryCard.leadingAnchor, constant: 12),
            expenseRow.trailingAnchor.constraint(equalTo: summaryCard.trailingAnchor, constant: -12),

            netRow.topAnchor.constraint(equalTo: expenseRow.bottomAnchor, constant: 8),
            netRow.leadingAnchor.constraint(equalTo: summaryCard.leadingAnchor, constant: 12),
            netRow.trailingAnchor.constraint(equalTo: summaryCard.trailingAnchor, constant: -12),
            netRow.bottomAnchor.constraint(equalTo: summaryCard.bottomAnchor, constant: -12),

            battleBanner.topAnchor.constraint(equalTo: summaryCard.bottomAnchor, constant: 12),
            battleBanner.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            battleBanner.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            battleBanner.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),

            battleLabel.topAnchor.constraint(equalTo: battleBanner.topAnchor, constant: 10),
            battleLabel.bottomAnchor.constraint(equalTo: battleBanner.bottomAnchor, constant: -10),
            battleLabel.leadingAnchor.constraint(equalTo: battleBanner.leadingAnchor, constant: 12),
            battleLabel.trailingAnchor.constraint(equalTo: battleBanner.trailingAnchor, constant: -12),

            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - Load

    private func loadAndRender() {
        allTransactions = AppStorage.shared.loadAllTransactions()
        recompute()
        render()
        tableView.reloadData()
    }

    // MARK: - PDF Import

    @objc private func importPDF() {
        let sheet = StatementImportSheet()
        sheet.onChooseFile = { [weak self] in self?.chooseStatementPDF() }
        present(sheet, animated: true)
    }

    private func chooseStatementPDF() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await AIConsent.request(from: self)
            self.showStatementPicker()
        }
    }

    private func showStatementPicker() {
        if #available(iOS 14.0, *) {
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.pdf], asCopy: true)
            picker.delegate = self; picker.allowsMultipleSelection = false
            present(picker, animated: true)
        } else {
            let picker = UIDocumentPickerViewController(documentTypes: ["com.adobe.pdf"], in: .import)
            picker.delegate = self; picker.allowsMultipleSelection = false
            present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        setImporting(true)
        progressOverlay.update(progress: 0.04, title: L10n.text("Читаем выписку"), detail: L10n.text("Извлекаем операции из PDF"))

        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await Task.detached(priority: .userInitiated) {
                let started = url.startAccessingSecurityScopedResource()
                defer { if started { url.stopAccessingSecurityScopedResource() } }
                return KaspiPDFParser().parse(pdfURL: url)
            }.value
            self.handleParsedStatement(result)
        }
    }

    private func handleParsedStatement(_ result: KaspiPDFParser.ParseResult) {
        progressOverlay.update(progress: 0.18, title: L10n.text("Операции найдены"), detail: L10n.text("Проверяем данные и дубликаты"))

        if let issue = result.issue {
            setImporting(false)
            showAlert(title: issue.title, message: issue.message)
            return
        }

        if !result.errors.isEmpty {
            setImporting(false)
            showAlert(title: L10n.text("Ошибка парсинга"), message: result.errors.prefix(5).joined(separator: "\n"))
            return
        }

        guard !result.transactions.isEmpty else {
            setImporting(false)
            showAlert(title: L10n.text("Операции не найдены"), message: L10n.text("Нужна выписка по карте на английском в формате PDF с колонками Date, Amount, Transaction и Details. Сохраните оригинальный PDF из банковского приложения, а не скриншот."))
            return
        }

        // Keep only genuinely new calendar days. A wider statement can safely
        // add its extra days without duplicating the already imported period.
        let fingerprint = AppStorage.shared.makeFingerprint(result.transactions)
        let importPlan = AppStorage.shared.prepareStatementImport(result.transactions)
        if importPlan.isFullyOverlapping {
            let df = DateFormatter(); df.dateFormat = "dd.MM.yyyy"
            let overlapText: String
            if let from = importPlan.overlapFrom, let to = importPlan.overlapTo {
                overlapText = Calendar.current.isDate(from, inSameDayAs: to)
                    ? df.string(from: from)
                    : "\(df.string(from: from)) – \(df.string(from: to))"
            } else {
                overlapText = L10n.text("весь период")
            }
            setImporting(false)
            let title = L10n.text("Новых операций нет")
            let message = L10n.text("Период {0} уже загружен. Повторяющиеся дни и операции не были добавлены.", overlapText)
            let ids = Set(result.transactions.map(\.id))
            let remaining = AppStorage.shared.transactionsForCategoryAudit(statementIDs: ids).count
            if remaining > 0 {
                let detail = message + "\n\n" + L10n.text("Операций в очереди на AI-проверку: {0}", String(remaining))
                let notice = FinLitNoticeSheet(title: title, detail: detail, action: L10n.text("К проверке категорий")) { [weak self] in
                    self?.showCategoryReview(statementIDs: ids)
                }
                present(notice, animated: true)
            } else {
                showAlert(title: title, message: message)
            }
            return
        }

        let parsedTransactions = importPlan.newTransactions
        Task { [weak self] in
            guard let self else { return }

            var assessments: [CategoryAuditAssessment] = []
            var aiNotice: String?
            if AIPrivacyPreferences().isAllowed {
                // On a long statement, spend the first batch on the rows most
                // likely to benefit before the shared quota or time runs out.
                let ambiguous = parsedTransactions.filter { $0.category == .other || $0.category == .shopping }
                let remaining = parsedTransactions.filter { $0.category != .other && $0.category != .shopping }
                let rows = ambiguous + remaining
                if !rows.isEmpty {
                    self.progressOverlay.beginAIProgress(totalTransactions: rows.count)
                    do {
                        let result = try await OpenRouterCategorizer.shared.auditCategories(rows,
                            onBatch: { assessments.append(contentsOf: $0) },
                            progress: { [weak self] processed, total in
                                self?.progressOverlay.reportRealAIProgress(processed: processed, total: total)
                            }, onRequest: { [weak self] batch, count in
                                self?.progressOverlay.reportWaitingForAI(batch: batch, count: count)
                            }, timeBudget: nil)
                        aiNotice = result.errorMessage
                    } catch {
                        aiNotice = error.localizedDescription
                    }
                }
            } else {
                self.progressOverlay.update(progress: 0.92, title: L10n.text("Локальная обработка"), detail: L10n.text("Категории определены на устройстве"))
            }

            let byID = Dictionary(assessments.map { ($0.snapshot.id, $0) }, uniquingKeysWith: { first, _ in first })
            var applied: [CategoryAuditAssessment] = []
            let categorizedTransactions = parsedTransactions.map { row in
                guard let assessment = byID[row.id], assessment.snapshot.matches(row) else { return row }
                let (updated, record) = assessment.appliedDuringImport(to: row)
                applied.append(record)
                return updated
            }
            self.progressOverlay.update(progress: 0.97, title: L10n.text("Сохраняем результат"), detail: L10n.text("Обновляем аналитику"))
            self.finishImport(transactions: categorizedTransactions, fingerprint: fingerprint,
                assessments: applied, aiNotice: aiNotice, importPlan: importPlan)
        }
    }

    private func finishImport(
        transactions: [Transaction],
        fingerprint: String,
        assessments: [CategoryAuditAssessment],
        aiNotice: String?,
        importPlan: StatementImportPlan
    ) {
        progressOverlay.update(progress: 1, title: L10n.text("Готово"), detail: L10n.text("Аналитика обновлена"))
        AppStorage.shared.markAsImported(fingerprint, plan: importPlan)
        allTransactions = AppStorage.shared.mergeTransactions(transactions)
        let aiCategorizedCount = AppStorage.shared.saveCategoryAssessments(assessments)
        AppStorage.shared.recalculateAndSaveNet()
        GamificationManager.shared.recordStatementImport(
            eventID: fingerprint,
            count: transactions.count
        )

        recompute()
        render()
        tableView.reloadData()
        let df = DateFormatter(); df.dateFormat = "dd.MM.yyyy"
        let sorted = transactions.sorted { $0.date < $1.date }
        let from = df.string(from: sorted.first!.date)
        let to = df.string(from: sorted.last!.date)
        let mode: String
        if aiCategorizedCount == 0 { mode = L10n.text("Использованы локальные категории") }
        else if aiCategorizedCount < transactions.count { mode = L10n.text("AI проверил {0} из {1} операций; остальные обработаны локально", String(describing: aiCategorizedCount), String(describing: transactions.count)) }
        else { mode = L10n.text("AI проверил {0} из {1} операций", String(aiCategorizedCount), String(transactions.count)) }

        var message = L10n.text("Добавлено {0} транзакций ({1} – {2})\n{3}", String(describing: transactions.count), String(describing: from), String(describing: to), String(describing: mode))
        if let aiNotice { message += "\n" + aiNotice }
        if importPlan.hasOverlap {
            message += L10n.text("\nПропущено повторяющихся операций: {0}", String(describing: importPlan.skippedTransactionCount))
        }
        message += L10n.text("\nВсего накоплено: {0} транзакций", String(describing: allTransactions.count))
        let importedIDs = Set(transactions.map(\.id))
        let pendingReviews = AppStorage.shared.categoryReviewItems().filter { importedIDs.contains($0.id) }.count
        if pendingReviews > 0 {
            message += "\n\n" + L10n.text("Категории для уточнения: {0}. При необходимости их можно поправить.", String(pendingReviews))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self else { return }
            self.setImporting(false)
            if pendingReviews == 0 {
                self.showAlert(title: L10n.text("Выписка добавлена"), message: message)
            } else {
                let notice = FinLitNoticeSheet(title: L10n.text("Выписка добавлена"), detail: message,
                    symbol: "checkmark.circle.fill", action: L10n.text("К проверке категорий")) { [weak self] in
                    self?.openCategoryReview()
                }
                self.present(notice, animated: true)
            }
        }
    }

    private func setImporting(_ importing: Bool) {
        isImporting = importing
        importButton.isEnabled = !importing
        resetButton.isEnabled = !importing
        categoryReviewButton.isEnabled = !importing && !allTransactions.isEmpty
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = !importing }
        importButton.alpha = importing ? 0.65 : 1
        importButton.configuration?.title = importing ? L10n.text("Анализируем выписку…") : L10n.text("Добавить выписку")
        if importing {
            progressOverlay.present(in: view)
        } else {
            progressOverlay.dismiss()
        }
    }

    @objc private func openCategoryReview() {
        showCategoryReview()
    }

    private func showCategoryReview(statementIDs: Set<String>? = nil) {
        let review = CategoryReviewViewController(statementIDs: statementIDs)
        review.onChange = { [weak self] in self?.loadAndRender() }
        navigationController?.pushViewController(review, animated: true)
    }

    @objc private func openAIChat() {
        let chat = AIChatViewController(transactions: allTransactions) { [weak self] corrections in
            guard let self else { return }
            self.allTransactions = AppStorage.shared.applyTransactionCorrections(corrections)
            self.recompute()
            self.render()
            self.tableView.reloadData()
        }
        let navigation = UINavigationController(rootViewController: chat)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
    }

    @objc private func openFinancialTools() {
        let tools = FinancialToolsViewController()
        navigationController?.pushViewController(tools, animated: true)
    }

    // MARK: - Reset

    @objc private func didTapReset() {
        guard !isImporting else { return }
        let alert = UIAlertController(
            title: L10n.text("Сбросить все данные?"),
            message: L10n.text("Все загруженные выписки и история транзакций будут удалены. Это действие нельзя отменить."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.text("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.text("Сбросить"), style: .destructive, handler: { [weak self] _ in
            AppStorage.shared.clearAllTransactions()
            self?.loadAndRender()
        }))
        present(alert, animated: true)
    }

    // MARK: - Computation

    private func recompute() {
        let expenses = allTransactions.filter { $0.amount < 0 }
        let incomes  = allTransactions.filter { $0.amount > 0 }

        totalIncome  = incomes.reduce(0.0)  { $0 + $1.amount }
        totalExpense = expenses.reduce(0.0) { $0 + (-$1.amount) }
        netSavings   = totalIncome - totalExpense

        let expenseGrouped = Dictionary(grouping: expenses, by: { $0.category })
        expenseTotals = expenseGrouped
            .map { (cat, list) in (cat, list.reduce(0.0) { $0 + (-$1.amount) }) }
            .sorted { $0.1 > $1.1 }

        let incomeGrouped = Dictionary(grouping: incomes, by: { $0.category })
        incomeTotals = incomeGrouped
            .map { (cat, list) in (cat, list.reduce(0.0) { $0 + $1.amount }) }
            .sorted { $0.1 > $1.1 }
    }

    private func render() {
        let pending = AppStorage.shared.categoryReviewItems().count
        categoryReviewButton.configuration?.title = pending > 0 ? L10n.text("Проверка · {0}", String(describing: pending)) : L10n.text("Проверка")
        categoryReviewButton.accessibilityLabel = L10n.text("Проверка категорий. Ждут решения: {0}", String(describing: pending))
        categoryReviewButton.isEnabled = !isImporting && !allTransactions.isEmpty
        defer { view.setNeedsLayout() }
        guard !allTransactions.isEmpty else {
            if tableView.tableFooterView == nil {
                let empty = FinLitEmptyStateView(
                    symbol: "chart.bar.xaxis",
                    title: L10n.text("Ваша история денег"),
                    detail: L10n.text("Добавьте первую выписку — здесь появятся категории, структура расходов и доходы.")
                )
                empty.frame.size.height = 240
                tableView.tableFooterView = empty
            }
            battleLabel.text = nil
            incomeRow.setValue("—")
            expenseRow.setValue("—")
            netRow.setValue("—")
            statLabel.text = L10n.text("Выписки не загружены")
            battleBanner.isHidden = true
            resetButton.isHidden = true
            return
        }

        tableView.tableFooterView = nil
        resetButton.isHidden = false

        // Диапазон дат
        let sorted = allTransactions.sorted { $0.date < $1.date }
        let df = DateFormatter(); df.dateFormat = "dd.MM.yyyy"
        let fromDate = df.string(from: sorted.first!.date)
        let toDate   = df.string(from: sorted.last!.date)
        statLabel.text = L10n.text("{0} – {1}  •  {2} транзакций", String(describing: fromDate), String(describing: toDate), String(describing: allTransactions.count))

        incomeRow.setValue(formatMoneyAbs(totalIncome))
        expenseRow.setValue(formatMoneyAbs(totalExpense))
        netRow.setValue(formatMoneyNet(netSavings))
        netRow.setValueColor(netSavings >= 0 ? .systemGreen : .systemRed)

        // Battle banner
        let goalStatementSavings = AppStorage.shared.loadGoalStatementSavings()
        battleBanner.isHidden = netSavings >= 0 && goalStatementSavings == 0
        if netSavings >= 0 {
            battleBanner.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.12)
            battleLabel.textColor = .systemGreen
            battleLabel.text = L10n.text("+{0} из выписок учтено в цели", formatMoneyAbs(goalStatementSavings))
        } else {
            battleBanner.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.12)
            battleLabel.textColor = .systemOrange
            battleLabel.text = L10n.text("Расходы превышают доходы на {0}", String(describing: formatMoneyAbs(netSavings)))
        }
    }

    // MARK: - TableView

    func numberOfSections(in tableView: UITableView) -> Int { allTransactions.isEmpty ? 0 : 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? L10n.text("Расходы по категориям") : L10n.text("Доходы по категориям")
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? expenseTotals.count : incomeTotals.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AnalyticsCategory", for: indexPath) as! AnalyticsCategoryCell
        let item = indexPath.section == 0 ? expenseTotals[indexPath.row] : incomeTotals[indexPath.row]
        cell.configure(category: item.0, value: item.1, total: indexPath.section == 0 ? totalExpense : totalIncome)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = indexPath.section == 0 ? expenseTotals[indexPath.row] : incomeTotals[indexPath.row]
        let cat = item.0
        let wantIncome = indexPath.section == 1
        let list = allTransactions
            .filter { $0.category == cat && (wantIncome ? $0.amount > 0 : $0.amount < 0) }
            .sorted { $0.date > $1.date }
        let vc = CategoryDetailViewController(category: cat, transactions: list)
        navigationController?.pushViewController(vc, animated: true)
    }

    // MARK: - Formatting

    private func formatMoneyAbs(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2
        return "\(f.string(from: NSNumber(value: abs(v))) ?? "0") ₸"
    }

    private func formatMoneyNet(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2
        return "\(v < 0 ? "-" : "+")\(f.string(from: NSNumber(value: abs(v))) ?? "0") ₸"
    }

    private func showAlert(title: String, message: String) {
        present(FinLitNoticeSheet(title: title, detail: message), animated: true)
    }
}

// MARK: - SummaryRow

final class SummaryRow: UIView {
    private let iconBackground = UIView()
    private let iconView  = UIImageView()
    private let titleLbl  = UILabel()
    private let valueLbl  = UILabel()

    init(icon: String, color: UIColor, title: String) {
        super.init(frame: .zero)

        iconBackground.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.backgroundColor = color.withAlphaComponent(0.13)
        iconBackground.layer.cornerRadius = 15
        iconBackground.layer.cornerCurve = .continuous

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = UIImage(systemName: icon); iconView.tintColor = color
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)

        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.text = title; titleLbl.font = .systemFont(ofSize: 15, weight: .medium)
        titleLbl.textColor = .secondaryLabel

        valueLbl.translatesAutoresizingMaskIntoConstraints = false
        valueLbl.font = .systemFont(ofSize: 16, weight: .bold)
        valueLbl.textColor = color; valueLbl.textAlignment = .right; valueLbl.text = "—"

        addSubview(iconBackground); iconBackground.addSubview(iconView)
        addSubview(titleLbl); addSubview(valueLbl)

        NSLayoutConstraint.activate([
            iconBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconBackground.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconBackground.widthAnchor.constraint(equalToConstant: 30),
            iconBackground.heightAnchor.constraint(equalToConstant: 30),

            iconView.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

            titleLbl.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 10),
            titleLbl.centerYAnchor.constraint(equalTo: centerYAnchor),

            valueLbl.trailingAnchor.constraint(equalTo: trailingAnchor),
            valueLbl.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLbl.leadingAnchor.constraint(greaterThanOrEqualTo: titleLbl.trailingAnchor, constant: 8),

            heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func setValue(_ text: String) { valueLbl.text = text }
    func setValueColor(_ color: UIColor) { valueLbl.textColor = color }
}

// MARK: - Import progress

final class ImportProgressView: UIView {
    private let card = UIView()
    private let iconBackground = UIView()
    private let symbol = UIImageView(image: UIImage(systemName: "sparkles"))
    private let stageLabel = UILabel()
    private let percentLabel = UILabel()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let estimateLabel = UILabel()

    private var displayedProgress = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = UIColor.black.withAlphaComponent(0.52)
        alpha = 0

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = FinLitTheme.elevatedSurface
        card.layer.cornerRadius = 28
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.28
        card.layer.shadowRadius = 30
        card.layer.shadowOffset = CGSize(width: 0, height: 16)

        iconBackground.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.backgroundColor = FinLitTheme.accentSoft
        iconBackground.layer.cornerRadius = 22
        iconBackground.layer.cornerCurve = .continuous

        symbol.translatesAutoresizingMaskIntoConstraints = false
        symbol.tintColor = FinLitTheme.accent
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 23, weight: .semibold)

        stageLabel.translatesAutoresizingMaskIntoConstraints = false
        stageLabel.text = L10n.text("ОБРАБОТКА ВЫПИСКИ")
        stageLabel.font = .systemFont(ofSize: 11, weight: .bold)
        stageLabel.textColor = .secondaryLabel

        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 30, weight: .bold)
        percentLabel.textColor = .label
        percentLabel.textAlignment = .right
        percentLabel.text = "0%"

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textAlignment = .left

        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.font = .systemFont(ofSize: 14, weight: .medium)
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .left
        detailLabel.numberOfLines = 2

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.progressTintColor = FinLitTheme.accent
        progressView.trackTintColor = .systemFill
        progressView.layer.cornerRadius = 5
        progressView.clipsToBounds = true

        estimateLabel.translatesAutoresizingMaskIntoConstraints = false
        estimateLabel.font = .systemFont(ofSize: 12, weight: .medium)
        estimateLabel.textColor = .tertiaryLabel
        estimateLabel.text = L10n.text("Подготавливаем данные…")

        addSubview(card)
        [iconBackground, stageLabel, percentLabel, titleLabel, detailLabel, progressView, estimateLabel].forEach(card.addSubview)
        iconBackground.addSubview(symbol)

        let column = contentColumn(in: safeAreaLayoutGuide, padding: 28, maxWidth: 440)
        NSLayoutConstraint.activate([
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: column.trailingAnchor),

            iconBackground.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            iconBackground.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            iconBackground.widthAnchor.constraint(equalToConstant: 44),
            iconBackground.heightAnchor.constraint(equalToConstant: 44),

            symbol.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

            stageLabel.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 12),
            stageLabel.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
            stageLabel.trailingAnchor.constraint(lessThanOrEqualTo: percentLabel.leadingAnchor, constant: -10),

            percentLabel.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
            percentLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),

            titleLabel.topAnchor.constraint(equalTo: iconBackground.bottomAnchor, constant: 22),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),

            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            detailLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            detailLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),

            progressView.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 24),
            progressView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            progressView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
            progressView.heightAnchor.constraint(equalToConstant: 10),

            estimateLabel.topAnchor.constraint(equalTo: progressView.bottomAnchor, constant: 11),
            estimateLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            estimateLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
            estimateLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func present(in container: UIView) {
        guard superview == nil else { return }
        container.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: container.topAnchor),
            leadingAnchor.constraint(equalTo: container.leadingAnchor),
            trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        container.layoutIfNeeded()
        UIView.animate(withDuration: 0.22) { self.alpha = 1 }
    }

    func update(progress: Double, title: String, detail: String) {
        let value = min(max(progress, 0), 1)
        titleLabel.text = title
        detailLabel.text = detail
        if value < 0.22 {
            estimateLabel.text = L10n.text("Подготавливаем данные…")
        } else if value >= 0.97 {
            estimateLabel.text = value >= 1 ? L10n.text("Все этапы завершены") : L10n.text("Осталось совсем немного")
        }
        setVisualProgress(value)
    }

    func beginAIProgress(totalTransactions: Int) {
        titleLabel.text = L10n.text("AI анализирует операции")
        detailLabel.text = L10n.text("AI проверяет категории · 0 из {0}", String(totalTransactions))
        setVisualProgress(0.22)
    }

    func reportWaitingForAI(batch: Int, count: Int) {
        estimateLabel.text = L10n.text("Ждём ответ AI · группа {0} из {1}", String(batch), String(count))
    }

    func reportRealAIProgress(processed: Int, total: Int) {
        guard total > 0 else { return }
        let fraction = Double(min(processed, total)) / Double(total)
        detailLabel.text = L10n.text("AI проверил {0} из {1} операций", String(processed), String(total))
        setVisualProgress(0.22 + fraction * 0.70)
        estimateLabel.text = L10n.text("Ответ получен • формируем аналитику")
    }

    private func setVisualProgress(_ progress: Double) {
        let value = min(max(progress, displayedProgress), 1)
        displayedProgress = value
        percentLabel.text = "\(Int(value * 100))%"
        progressView.setProgress(Float(value), animated: true)
    }

    func dismiss() {
        guard superview != nil else { return }
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in
            self.removeFromSuperview()
            self.progressView.progress = 0
            self.displayedProgress = 0
            self.percentLabel.text = "0%"
        }
    }
}
