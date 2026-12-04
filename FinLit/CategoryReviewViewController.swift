import UIKit

final class CategoryReviewViewController: UITableViewController {
    private let statementIDs: Set<String>?
    private var items: [CategoryReviewItem] = []
    private var rememberChoices: [String: Bool] = [:]
    private let header = UIView()
    private let headerStack = UIStackView()
    private let summary = UILabel()
    private let queueStatus = UILabel()
    private let status = UILabel()
    private let progressBar = UIProgressView(progressViewStyle: .default)
    private let activity = UIActivityIndicatorView(style: .medium)
    private let scanButton = UIButton(type: .system)
    private var task: Task<Void, Never>?
    private var runID: UUID?
    var isScanning: Bool { runID != nil }
    var onChange: (() -> Void)?

    init(statementIDs: Set<String>? = nil) {
        self.statementIDs = statementIDs
        super.init(style: .plain)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { task?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.text("Проверка категорий")
        navigationItem.largeTitleDisplayMode = .never
        tableView.backgroundColor = FinLitTheme.background
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 360
        tableView.contentInset.bottom = 24
        tableView.register(CategoryReviewCell.self, forCellReuseIdentifier: "Review")
        setupHeader()
        reloadItems()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true { stopScan() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sizeHeader()
    }

    private func setupHeader() {
        headerStack.axis = .vertical
        headerStack.spacing = 12
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        summary.font = FinLitTheme.font(23, weight: .bold, style: .title2)
        summary.numberOfLines = 0
        summary.adjustsFontForContentSizeCategory = true
        queueStatus.font = FinLitTheme.font(14, style: .subheadline)
        queueStatus.numberOfLines = 0
        queueStatus.textColor = .secondaryLabel
        queueStatus.adjustsFontForContentSizeCategory = true
        let detail = UILabel()
        detail.text = L10n.text("Подтвердите категорию или исправьте её. Суммы останутся прежними. Можно запомнить выбор для того же продавца и типа платежа.")
        detail.font = FinLitTheme.font(14, style: .subheadline)
        detail.numberOfLines = 0
        detail.textColor = .secondaryLabel
        detail.adjustsFontForContentSizeCategory = true
        status.font = FinLitTheme.font(13, style: .footnote)
        status.numberOfLines = 0
        status.textColor = .secondaryLabel
        FinLitTheme.configurePrimaryButton(scanButton, title: L10n.text("Проверить с AI"), image: "sparkles")
        scanButton.addTarget(self, action: #selector(scan), for: .touchUpInside)
        progressBar.progressTintColor = FinLitTheme.accent
        progressBar.isHidden = true
        progressBar.accessibilityLabel = L10n.text("Прогресс проверки")
        activity.color = FinLitTheme.accent
        let statusRow = UIStackView(arrangedSubviews: [activity, status])
        statusRow.spacing = 8
        statusRow.alignment = .center
        [summary, queueStatus, detail, scanButton, progressBar, statusRow].forEach { headerStack.addArrangedSubview($0) }
        header.addSubview(headerStack)
        let column = header.contentColumn(in: header.layoutMarginsGuide, padding: 0, maxWidth: 680)
        header.directionalLayoutMargins = .init(top: 0, leading: 20, bottom: 0, trailing: 20)
        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: header.topAnchor, constant: 18),
            headerStack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            headerStack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            headerStack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -18)
        ])
    }

    private func sizeHeader() {
        tableView.fitTableHeader(header)
    }

    private func reloadItems() {
        items = AppStorage.shared.categoryReviewItems().filter { statementIDs?.contains($0.id) ?? true }
        let available = AppStorage.shared.transactionsForCategoryAudit(statementIDs: statementIDs)
        let remaining = available.count
        summary.text = L10n.text("Предложений к рассмотрению: {0}", String(items.count))
        queueStatus.text = remaining > 0
            ? L10n.text("Операций в очереди на AI-проверку: {0}", String(remaining))
            : L10n.text("Очередь на AI-проверку пуста.")
        if runID == nil {
            scanButton.configuration?.title = remaining > 0
                ? L10n.text("Проверить с AI · {0}", String(remaining)) : L10n.text("Проверить с AI")
            scanButton.configuration?.showsActivityIndicator = false
            activity.stopAnimating()
            scanButton.isHidden = remaining == 0
            scanButton.isEnabled = remaining > 0
            status.isHidden = status.text?.isEmpty ?? true
        }
        if items.isEmpty {
            let empty = FinLitEmptyStateView(symbol: "checkmark.shield", title: L10n.text("Пока нет предложений"), detail: remaining > 0
                ? L10n.text("Здесь появятся операции, категории которых AI предложит изменить или уточнить.")
                : L10n.text("Операций, требующих вашего решения, сейчас нет."))
            empty.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 250)
            tableView.tableFooterView = empty
        } else { tableView.tableFooterView = nil }
        tableView.reloadData()
        sizeHeader()
        onChange?()
    }

    private func auditRows(from rows: [Transaction]) -> [Transaction] {
        let pending = Set(items.map(\.id))
        let disputed = rows.filter { pending.contains($0.id) }
        return disputed + rows.filter { !pending.contains($0.id) }
    }

    @objc private func scan() {
        if runID != nil { stopScan(); return }
        Task { @MainActor [weak self] in
            guard let self, self.runID == nil else { return }
            self.scanButton.isEnabled = false
            guard await AIConsent.request(from: self, reconsider: !AIPrivacyPreferences().isAllowed) else {
                self.status.text = L10n.text("AI выключен. Можно подтвердить или исправить категории вручную.")
                self.reloadItems()
                return
            }
            self.beginScan()
        }
    }

    private func beginScan() {
        guard runID == nil else { return }
        let rows = auditRows(from: AppStorage.shared.transactionsForCategoryAudit(statementIDs: statementIDs))
        guard !rows.isEmpty else { reloadItems(); return }
        let id = UUID()
        runID = id
        let existingSuggestionIDs = Set(items.map(\.id))
        scanButton.configuration?.title = L10n.text("Остановить проверку")
        scanButton.isEnabled = true
        progressBar.progress = 0
        progressBar.isHidden = false
        progressBar.accessibilityValue = "0%"
        activity.startAnimating()
        status.isHidden = false
        status.text = L10n.text("AI проверяет категории · 0 из {0}", String(describing: rows.count))
        sizeHeader()
        task = Task { [weak self] in
            do {
                let result = try await OpenRouterCategorizer.shared.auditCategories(rows, onBatch: { [weak self] assessments in
                    guard let self, self.runID == id else { return }
                    let saved = AppStorage.shared.saveCategoryAssessments(assessments)
                    GamificationManager.shared.recordAIReview(correctionCount: 0, reviewedCount: saved)
                    self.reloadItems()
                }, progress: { [weak self] checked, total in
                    guard let self, self.runID == id else { return }
                    let fraction = Float(checked) / Float(total)
                    let percentage = fraction.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))
                    self.status.text = L10n.text("AI проверил {0} из {1} операций", String(checked), String(total)) + " · " + percentage
                    self.progressBar.setProgress(fraction, animated: true)
                    self.progressBar.accessibilityValue = percentage
                    self.sizeHeader()
                }, onRequest: { [weak self] batch, batchCount in
                    guard let self, self.runID == id else { return }
                    let checked = self.status.text ?? ""
                    let waiting = L10n.text("Ждём ответ AI · группа {0} из {1}", String(batch), String(batchCount))
                    self.status.text = checked + "\n" + waiting
                    self.sizeHeader()
                })
                guard let self, self.runID == id, !Task.isCancelled else { return }
                self.runID = nil
                let incomplete = rows.count - result.checkedCount
                let newSuggestions = self.items.filter { !existingSuggestionIDs.contains($0.id) }.count
                let outcome = L10n.text("Проверено {0} из {1}. Новых предложений: {2}.",
                    String(result.checkedCount), String(rows.count), String(newSuggestions))
                self.status.text = result.errorMessage.map { L10n.text("Проверено {0} из {1}. {2} Нажмите проверку ещё раз, чтобы продолжить.", String(describing: result.checkedCount), String(describing: rows.count), String(describing: $0)) }
                    ?? (incomplete > 0 ? outcome + " " + L10n.text("Для остальных операций можно продолжить проверку.") : outcome)
                self.reloadItems()
            } catch {
                guard let self, self.runID == id, !Task.isCancelled else { return }
                self.runID = nil
                self.status.text = L10n.text("Проверку не удалось завершить: {0} Можно повторить.", String(describing: error.localizedDescription))
                self.reloadItems()
            }
        }
    }

    private func stopScan() {
        task?.cancel()
        task = nil
        runID = nil
        status.text = L10n.text("Проверка остановлена. Уже полученные предложения сохранены.")
        reloadItems()
    }

    private func resolve(_ item: CategoryReviewItem, category: TxCategory) {
        let saved = AppStorage.shared.resolveCategoryReview(item.snapshot, category: category, remember: rememberChoices[item.id] ?? true)
        if saved == nil {
            present(FinLitNoticeSheet(title: L10n.text("Операция уже изменилась"), detail: L10n.text("Список обновлён. Проверьте актуальные данные перед выбором категории.")), animated: true)
        } else {
            if runID == nil {
                status.text = L10n.text("Категория подтверждена: {0}", category.displayName)
                progressBar.isHidden = true
            }
            UISelectionFeedbackGenerator().selectionChanged()
            UIAccessibility.post(notification: .announcement, argument: L10n.text("Категория подтверждена: {0}", String(describing: category.displayName)))
        }
        reloadItems()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "Review", for: indexPath) as! CategoryReviewCell
        cell.configure(item, remember: rememberChoices[item.id] ?? true,
                       onRemember: { [weak self] in self?.rememberChoices[item.id] = $0 },
                       onChoose: { [weak self] in self?.resolve(item, category: $0) })
        return cell
    }
}

private final class CategoryReviewCell: UITableViewCell {
    private let card = UIView()
    private let stack = UIStackView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        FinLitTheme.styleCard(card)
        stack.axis = .vertical
        stack.spacing = 12
        [card, stack].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        contentView.addSubview(card)
        card.addSubview(stack)
        let column = contentView.contentColumn(in: contentView.safeAreaLayoutGuide, padding: 16, maxWidth: 688)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            card.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, size: CGFloat = 14, weight: UIFont.Weight = .regular, color: UIColor = .label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.numberOfLines = 0
        label.font = FinLitTheme.font(size, weight: weight)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        return label
    }

    func configure(_ item: CategoryReviewItem, remember: Bool, onRemember: @escaping (Bool) -> Void, onChoose: @escaping (TxCategory) -> Void) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let row = item.transaction
        let date = DateFormatter(); date.dateFormat = "dd.MM.yyyy"
        stack.addArrangedSubview(label(item.fromAI ? L10n.text("ПРЕДЛОЖЕНИЕ AI") : L10n.text("НУЖНО УТОЧНИТЬ"), size: 11, weight: .bold, color: FinLitTheme.accent))
        stack.addArrangedSubview(label(row.merchant, size: 19, weight: .semibold))
        stack.addArrangedSubview(label("\(date.string(from: row.date)) · \(AssistantAnalytics.money(row.amount))", color: .secondaryLabel))
        stack.addArrangedSubview(label(L10n.text("Сейчас: {0}", String(describing: row.category.displayName)), weight: .medium))
        if let proposed = item.suggestedCategory, proposed != row.category {
            stack.addArrangedSubview(label(L10n.text("Предложение: {0}", String(describing: proposed.displayName)), weight: .semibold, color: FinLitTheme.accent))
        }
        stack.addArrangedSubview(label(OpenRouterCategorizer.assistantDisplayText(L10n.text(item.reason)), color: .secondaryLabel))
        let toggle = UISwitch()
        toggle.isOn = remember
        toggle.onTintColor = FinLitTheme.buttonFill
        toggle.accessibilityLabel = L10n.text("Запомнить категорию для похожих платежей")
        toggle.addAction(UIAction { [weak toggle] _ in if let toggle { onRemember(toggle.isOn) } }, for: .valueChanged)
        let rememberRow = UIStackView(arrangedSubviews: [label(L10n.text("Запомнить для похожих платежей"), size: 13), toggle])
        rememberRow.alignment = .center
        rememberRow.spacing = 12
        stack.addArrangedSubview(rememberRow)
        if let proposed = item.suggestedCategory, proposed != row.category {
            let accept = UIButton(type: .system)
            FinLitTheme.configurePrimaryButton(accept, title: L10n.text("Принять · {0}", String(describing: proposed.displayName)), image: "checkmark")
            accept.addAction(UIAction { _ in onChoose(proposed) }, for: .touchUpInside)
            stack.addArrangedSubview(accept)
        }
        let keep = UIButton(type: .system)
        var keepConfig = UIButton.Configuration.gray()
        keepConfig.title = L10n.text("Оставить · {0}", String(describing: row.category.displayName))
        keepConfig.titleLineBreakMode = .byWordWrapping
        keepConfig.image = UIImage(systemName: "checkmark.circle")
        keepConfig.imagePadding = 8
        keepConfig.baseForegroundColor = .label
        keepConfig.contentInsets = .init(top: 13, leading: 12, bottom: 13, trailing: 12)
        keep.configuration = keepConfig
        keep.addAction(UIAction { _ in onChoose(row.category) }, for: .touchUpInside)
        stack.addArrangedSubview(keep)
        let choose = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.title = L10n.text("Выбрать другую категорию")
        config.titleLineBreakMode = .byWordWrapping
        config.image = UIImage(systemName: "slider.horizontal.3")
        config.imagePadding = 8
        config.baseForegroundColor = FinLitTheme.accent
        config.contentInsets = .init(top: 12, leading: 8, bottom: 12, trailing: 8)
        choose.configuration = config
        choose.showsMenuAsPrimaryAction = true
        choose.menu = UIMenu(title: L10n.text("Категория операции"), children: TxCategory.allCases.map { category in
            UIAction(title: category.displayName, image: UIImage(systemName: category.icon), state: category == row.category ? .on : .off) { _ in onChoose(category) }
        })
        stack.addArrangedSubview(choose)
    }
}
