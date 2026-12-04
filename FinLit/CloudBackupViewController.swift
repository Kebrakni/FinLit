import UIKit

final class CloudBackupViewController: UITableViewController {
    private let backup = CloudProgressBackup.shared
    private let canRestore: () -> Bool
    private let onRestore: () -> Void

    init(canRestore: @escaping () -> Bool, onRestore: @escaping () -> Void) {
        self.canRestore = canRestore
        self.onRestore = onRestore
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.text("Резервная копия iCloud")
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            primaryAction: UIAction { [weak self] _ in self?.refresh() }
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = L10n.text("Обновить статус копии")
        tableView.backgroundColor = FinLitTheme.background
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 60
        NotificationCenter.default.addObserver(
            self, selector: #selector(render), name: CloudProgressBackup.changed, object: nil
        )
        render()
        refresh()
    }

    private func refresh() {
        Task { await backup.refresh() }
    }

    @objc private func render() {
        navigationItem.rightBarButtonItem?.isEnabled = !backup.isBusy
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : 4
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        return L10n.text("В копию входят цели, накопления, достижения, операции из выписок, правила категорий и история AI-чата. Копия хранится в вашем iCloud. Исходные PDF и игровая комната в неё не входят.")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = FinLitTheme.surface
        var content = cell.defaultContentConfiguration()
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        content.imageProperties.tintColor = FinLitTheme.accent
        if indexPath.section == 0 {
            if backup.isPaused {
                content.text = L10n.text("Автосохранение приостановлено")
            } else {
                content.text = L10n.text(backup.isEnabled ? "Автосохранение включено" : "Автосохранение выключено")
            }
            let date = backup.copyDate?.formatted(.dateTime.day().month().year().hour().minute().locale(L10n.locale))
            let copy = date.map { L10n.text("Последняя копия · {0}", $0) }
                ?? L10n.text(backup.isAvailable ? "В iCloud пока нет копии" : "Статус копии недоступен")
            content.secondaryText = [backup.isBusy ? L10n.text("Обновляем данные iCloud…") : backup.message, copy]
                .compactMap { $0 }.joined(separator: "\n")
            content.image = UIImage(systemName: "icloud")
            cell.selectionStyle = .none
        } else {
            let titles = [
                L10n.text(backup.isEnabled ? "Сохранить копию сейчас" : "Включить и сохранить копию"),
                L10n.text("Восстановить из копии"),
                L10n.text("Выключить автосохранение здесь"),
                L10n.text("Удалить копию из iCloud"),
            ]
            let symbols = ["icloud.and.arrow.up", "icloud.and.arrow.down", "pause.circle", "trash"]
            let enabled = [backup.isAvailable, backup.isAvailable && backup.hasCopy, backup.isEnabled, backup.isAvailable && backup.hasCopy]
            content.text = titles[indexPath.row]
            content.image = UIImage(systemName: symbols[indexPath.row])
            if indexPath.row == 3 {
                content.textProperties.color = .systemRed
                content.imageProperties.tintColor = .systemRed
            }
            cell.isUserInteractionEnabled = enabled[indexPath.row] && !backup.isBusy
            cell.contentView.alpha = cell.isUserInteractionEnabled ? 1 : 0.45
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, !backup.isBusy else { return }
        let version = backup.copyVersion
        switch indexPath.row {
        case 0:
            guard backup.hasCopy else {
                Task { await backup.save(replacing: version) }
                return
            }
            confirm("Заменить копию в iCloud?", detail: "Копия в iCloud будет заменена данными с этого устройства.", action: "Заменить копию") { [weak self] in
                guard let self else { return }
                Task { await self.backup.save(replacing: version) }
            }
        case 1:
            guard canRestore() else {
                let alert = UIAlertController(title: L10n.text("Обработка ещё выполняется"), message: L10n.text("Дождитесь завершения импорта или проверки категорий и повторите восстановление."), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: L10n.text("Понятно"), style: .default))
                present(alert, animated: true)
                return
            }
            confirm("Восстановить прогресс?", detail: "Копия заменит текущие цели, операции, достижения и историю чата на этом устройстве. После восстановления автосохранение будет включено.", action: "Восстановить") { [weak self] in
                guard let self else { return }
                Task {
                    if await self.backup.restore(version: version, canApply: {
                        self.viewIfLoaded?.window != nil
                            && self.tabBarController?.selectedViewController === self.navigationController
                            && self.canRestore()
                    }) { self.onRestore() }
                }
            }
        case 2:
            backup.stopOnThisDevice()
        case 3:
            confirm("Удалить облачную копию?", detail: "Копия в iCloud будет удалена. Данные на этом устройстве сохранятся.", action: "Удалить копию") { [weak self] in
                guard let self else { return }
                Task { await self.backup.deleteCopy(version: version) }
            }
        default: break
        }
    }

    private func confirm(_ title: String, detail: String, action: String, run: @escaping () -> Void) {
        let alert = UIAlertController(title: L10n.text(title), message: L10n.text(detail), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.text("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.text(action), style: .destructive) { _ in run() })
        present(alert, animated: true)
    }
}
