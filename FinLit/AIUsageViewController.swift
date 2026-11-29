import UIKit

final class AIUsageViewController: UITableViewController {
    private var capacity: OpenRouterCategorizer.SharedAIStatus?
    private var chat: OpenRouterCategorizer.ChatUsage?
    private var loadTask: Task<Void, Never>?
    private var loading = false

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }
    deinit { loadTask?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.text("Лимиты AI")
        navigationItem.largeTitleDisplayMode = .never
        tableView.backgroundColor = FinLitTheme.background
        tableView.rowHeight = UITableView.automaticDimension
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(refreshStatus), for: .valueChanged)
        refreshControl = refresh
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"),
            style: .plain, target: self, action: #selector(refreshStatus))
        navigationItem.rightBarButtonItem?.accessibilityLabel = L10n.text("Обновить лимиты")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshStatus()
    }

    @objc private func refreshStatus() {
        guard !loading else { return }
        loading = true
        tableView.reloadData()
        let allowed = AIPrivacyPreferences().isAllowed
        loadTask = Task { [weak self] in
            let service = OpenRouterCategorizer.shared
            async let shared = try? service.sharedAIStatus()
            async let personal = allowed ? try? service.chatUsage() : nil
            let (sharedResult, personalResult) = await (shared, personal)
            guard let self, !Task.isCancelled else { return }
            self.capacity = sharedResult
            self.chat = personalResult
            self.loading = false
            self.refreshControl?.endRefreshing()
            self.tableView.reloadData()
        }
    }

    private func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 2 ? 4 : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        [L10n.text("Общий лимит приложения"), L10n.text("Личный лимит чата"), L10n.text("Что расходует запросы")][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? L10n.text("Это общий лимит Tengely. Провайдер может ограничить запросы раньше.") : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = FinLitTheme.surface
        cell.selectionStyle = .none
        var content = cell.defaultContentConfiguration()
        content.secondaryTextProperties.numberOfLines = 0
        content.textProperties.numberOfLines = 0
        let unavailable = loading ? L10n.text("Загружаем лимиты…") : L10n.text("Статус недоступен. Обновите экран позже.")
        switch indexPath.section {
        case 0:
            content.text = capacity.map { L10n.text("Осталось {0} из {1} запросов", String($0.remainingRequests), String($0.dailyLimit)) } ?? unavailable
            if let capacity {
                let reset = L10n.text("Дневной лимит обновится {0}.", format(capacity.resetsAt))
                if let availableAt = capacity.availableAt {
                    content.secondaryText = L10n.text("Пауза до {0}.", format(availableAt)) + " " + reset
                } else {
                    content.secondaryText = reset
                }
            }
        case 1:
            content.text = L10n.text("100 000 токенов в сутки")
            if !AIPrivacyPreferences().isAllowed {
                content.secondaryText = L10n.text("AI выключен в настройках конфиденциальности.")
            } else if let chat {
                content.secondaryText = L10n.text("Доступно токенов: {0}. Обновление в 00:00 по Алматы.", chat.remainingTokens.formatted(.number.locale(L10n.locale)))
            } else {
                content.secondaryText = unavailable
            }
        default:
            let features = [
                (L10n.text("Чтение PDF"), L10n.text("На устройстве · 0 запросов"), "doc.text"),
                (L10n.text("Категории при импорте"), L10n.text("Обычно 1 запрос на группу до 40 операций. Если AI недоступен, используются категории на устройстве."), "tray.and.arrow.down"),
                (L10n.text("Проверка категорий"), L10n.text("1 запрос на группу до 40 операций. Готовые результаты сохраняются, проверку можно продолжить позже."), "checkmark.shield"),
                (L10n.text("Чат и миссии"), L10n.text("Обычно 1 запрос за ответ или подборку миссий. Быстрые расчёты в чате работают на устройстве. Повторные ответы тоже расходуют запросы."), "sparkles"),
            ]
            let (title, detail, icon) = features[indexPath.row]
            content.text = title
            content.secondaryText = detail
            content.image = UIImage(systemName: icon)
            content.imageProperties.tintColor = FinLitTheme.accent
        }
        cell.contentConfiguration = content
        return cell
    }
}
