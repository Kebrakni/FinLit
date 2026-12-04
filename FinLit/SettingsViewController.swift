import UIKit

final class SettingsViewController: UITableViewController {
    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.text("Настройки")
        view.backgroundColor = FinLitTheme.background
        tableView.backgroundColor = FinLitTheme.background
        tableView.separatorColor = FinLitTheme.outline
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 90
        tableView.sectionHeaderTopPadding = 12
        tableView.contentInset.bottom = 24
        tableView.register(AppearanceOptionsCell.self, forCellReuseIdentifier: "Appearance")
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 6 }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        [0, 1, 2, 5].contains(section) ? 2 : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        [L10n.text("Оформление"), L10n.text("Аккаунт"), L10n.text("Конфиденциальность"), L10n.text("Выписки"), "AI", L10n.text("О приложении")][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0: return L10n.text("Выбор сохраняется. Режим «Системная» автоматически следует светлой или тёмной теме устройства.")
        case 2: return AIPrivacyPreferences().isAllowed ? L10n.text("Разрешение можно отозвать в любой момент. Новые данные перестанут отправляться в AI.") : L10n.text("AI выключен. Доступны локальная обработка выписок, аналитика и ручные исправления.")
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 && indexPath.row == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "Appearance", for: indexPath) as! AppearanceOptionsCell
            cell.configure(selected: AppearanceManager.shared.choice) { [weak cell] choice in
                AppearanceManager.shared.select(choice)
                cell?.select(choice)
                UISelectionFeedbackGenerator().selectionChanged()
            }
            return cell
        }

        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = FinLitTheme.surface
        var content = cell.defaultContentConfiguration()
        content.textProperties.font = FinLitTheme.font(16, weight: .semibold)
        content.textProperties.color = .label
        content.secondaryTextProperties.font = FinLitTheme.font(13, style: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        content.directionalLayoutMargins = .init(top: 18, leading: 18, bottom: 18, trailing: 18)
        content.imageProperties.tintColor = FinLitTheme.accent
        content.imageProperties.maximumSize = CGSize(width: 28, height: 28)
        switch indexPath.section {
        case 0:
            content.text = L10n.text("Язык приложения")
            content.secondaryText = L10n.language.name
            content.image = UIImage(systemName: "globe")
            cell.accessoryType = .disclosureIndicator
        case 1 where indexPath.row == 0:
            content.text = UserDefaults.standard.string(forKey: "battle_my_name") ?? L10n.text("Локальный профиль")
            content.secondaryText = L10n.text("На этом устройстве")
            content.image = UIImage(systemName: "person.crop.circle")
            cell.accessoryType = .disclosureIndicator
        case 1:
            content.text = L10n.text("Резервная копия iCloud")
            content.secondaryText = L10n.text("Сохранение и восстановление прогресса")
            content.image = UIImage(systemName: "icloud")
            cell.accessoryType = .disclosureIndicator
        case 2:
            if indexPath.row == 0 {
                content.text = L10n.text("Обработка с AI")
                content.secondaryText = AIPrivacyPreferences().isAllowed ? L10n.text("Разрешена · Firebase, OpenRouter, NVIDIA") : L10n.text("Выключена · локальный режим")
                content.image = UIImage(systemName: "hand.raised")
            } else {
                content.text = L10n.text("Политика конфиденциальности")
                content.secondaryText = L10n.text("Данные, получатели и ваши права")
                content.image = UIImage(systemName: "doc.text.magnifyingglass")
            }
            cell.accessoryType = .disclosureIndicator
        case 3:
            content.text = L10n.text("Поддерживаемая выписка")
            content.secondaryText = L10n.text("PDF · English · операции в тенге")
            content.image = UIImage(systemName: "doc.text")
            cell.accessoryType = .disclosureIndicator
        case 4:
            content.text = L10n.text("Лимиты AI")
            content.secondaryText = L10n.text("Общий запас запросов и личный лимит чата")
            content.image = UIImage(systemName: "gauge.with.dots.needle.50percent")
            cell.accessoryType = .disclosureIndicator
        case 5 where indexPath.row == 1:
            content.text = L10n.text("Поддержка")
            content.image = UIImage(systemName: "questionmark.circle")
            cell.accessoryType = .disclosureIndicator
        default:
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
            content.text = "Tengely"
            content.secondaryText = L10n.text("Личные финансы с ясной целью\nВерсия {0} ({1})", String(describing: version), String(describing: build))
            content.image = UIImage(systemName: "sparkles")
            cell.selectionStyle = .none
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.section {
        case 0:
            guard indexPath.row == 1 else { return }
            let sheet = UIAlertController(title: L10n.text("Язык приложения"), message: nil, preferredStyle: .actionSheet)
            for language in AppLanguage.allCases {
                sheet.addAction(UIAlertAction(title: language.name, style: .default) { [weak self] _ in self?.selectLanguage(language) })
            }
            sheet.addAction(UIAlertAction(title: L10n.text("Отмена"), style: .cancel))
            if let popover = sheet.popoverPresentationController {
                popover.sourceView = tableView
                popover.sourceRect = tableView.rectForRow(at: indexPath)
            }
            present(sheet, animated: true)
        case 1 where indexPath.row == 0:
            present(FinLitNoticeSheet(
                title: L10n.text("Ваш профиль"),
                detail: L10n.text("В битвах используется ваш игровой профиль. Чтобы восстановить личный прогресс после переустановки, включите резервную копию iCloud в настройках Tengely.")
            ), animated: true)
        case 1:
            let controller = CloudBackupViewController(
                canRestore: { [weak self] in self?.canRestoreProgress == true },
                onRestore: { [weak self] in self?.refreshAfterRestore() }
            )
            navigationController?.pushViewController(controller, animated: true)
        case 2:
            if indexPath.row == 0 {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await AIConsent.request(from: self, reconsider: true)
                    self.tableView.reloadData()
                }
            } else { navigationController?.pushViewController(PrivacyPolicyViewController(), animated: true) }
        case 3:
            present(FinLitNoticeSheet(
                title: L10n.text("Как подготовить выписку"),
                detail: L10n.text("Сейчас поддерживается один шаблон: оригинальная английская PDF-выписка по карте в тенге с заголовком Balance statement и колонками Date, Amount, Transaction, Details.\n\n1. В банковском приложении откройте «Мой Банк» → карту в тенге → «Выписка» и выберите период.\n2. Выберите English / Английский.\n3. Сохраните PDF через «Поделиться» → «Сохранить в Файлы».\n4. В Аналитике нажмите «Добавить выписку».\n\nДругие шаблоны выписок, фото и скриншоты пока не поддерживаются.")
            ), animated: true)
        case 4:
            navigationController?.pushViewController(AIUsageViewController(), animated: true)
        case 5 where indexPath.row == 1:
            let address = L10n.language == .russian ? "https://finlit-9b600.web.app/support#ru" : "https://finlit-9b600.web.app/support"
            if let url = URL(string: address) { UIApplication.shared.open(url) }
        default: break
        }
    }

    private var canRestoreProgress: Bool {
        let screens = tabBarController?.viewControllers?.flatMap {
            ($0 as? UINavigationController)?.viewControllers ?? [$0]
        } ?? []
        return !screens.contains {
            ($0 as? AnalyticsViewController)?.isImporting == true || ($0 as? CategoryReviewViewController)?.isScanning == true
        }
    }

    private func refreshAfterRestore() {
        guard let tabs = tabBarController, let navigation = navigationController else { return }
        // Keep the backup screen open so it can display the result. Reopen
        // the three data screens with fresh state on the next tab selection.
        tabs.viewControllers?.compactMap { $0 as? UINavigationController }.filter { $0 !== navigation }.forEach {
            $0.popToRootViewController(animated: false)
        }
    }

    private func selectLanguage(_ language: AppLanguage) {
        guard language != L10n.language, let tabs = tabBarController else { return }
        let importing = tabs.viewControllers?.compactMap { ($0 as? UINavigationController)?.viewControllers.first as? AnalyticsViewController }.contains { $0.isImporting } ?? false
        guard !importing else {
            present(FinLitNoticeSheet(title: L10n.text("Импорт ещё выполняется"), detail: L10n.text("Дождитесь завершения импорта, затем измените язык.")), animated: true)
            return
        }
        LanguagePreferences().language = language
        BattleNotificationManager.shared.refreshLanguageIfScheduled()
        // Recreate presentation only; all financial data stays in shared storage.
        guard let window = view.window else { return }
        let replacement = MainTabBarController()
        replacement.loadViewIfNeeded()
        replacement.selectedIndex = 3
        UIView.transition(with: window, duration: 0.2, options: .transitionCrossDissolve) { window.rootViewController = replacement }
    }
}

private final class AppearanceOptionsCell: UITableViewCell {
    private let options = UIStackView()
    private var buttons: [AppearanceChoice: AppearanceOptionButton] = [:]
    private var onSelect: ((AppearanceChoice) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        options.spacing = 10
        options.distribution = .fillEqually
        options.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(options)
        NSLayoutConstraint.activate([
            options.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            options.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            options.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            options.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
        for choice in AppearanceChoice.allCases {
            let button = AppearanceOptionButton(choice: choice)
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(choice) }, for: .touchUpInside)
            buttons[choice] = button
            options.addArrangedSubview(button)
        }
        updateAxis()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: AppearanceOptionsCell, _: UITraitCollection) in
            cell.updateAxis()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(selected: AppearanceChoice, onSelect: @escaping (AppearanceChoice) -> Void) {
        self.onSelect = onSelect
        select(selected)
    }

    func select(_ choice: AppearanceChoice) {
        buttons.forEach { $0.value.isSelected = $0.key == choice }
    }

    private func updateAxis() {
        options.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
    }
}

private final class AppearanceOptionButton: UIButton {
    private let choice: AppearanceChoice
    private let name = UILabel()
    private let check = UIImageView()

    init(choice: AppearanceChoice) {
        self.choice = choice
        super.init(frame: .zero)
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        layer.borderWidth = 1.5
        let preview = AppearancePreviewView(choice: choice)
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.isUserInteractionEnabled = false
        preview.layer.cornerRadius = 12
        preview.clipsToBounds = true
        name.text = choice.title
        name.font = FinLitTheme.font(12, weight: .semibold, style: .caption1)
        name.adjustsFontForContentSizeCategory = true
        name.textAlignment = .center
        name.numberOfLines = 0
        check.contentMode = .scaleAspectFit
        [name, check].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; $0.isUserInteractionEnabled = false }
        [preview, name, check].forEach { addSubview($0) }
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            preview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            preview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            preview.heightAnchor.constraint(equalToConstant: 76),
            name.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 10),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            name.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
            check.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 6),
            check.centerXAnchor.constraint(equalTo: centerXAnchor),
            check.widthAnchor.constraint(equalToConstant: 20),
            check.heightAnchor.constraint(equalToConstant: 20),
            check.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
        accessibilityLabel = choice.title
        accessibilityHint = choice.detail
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (button: AppearanceOptionButton, _: UITraitCollection) in
            button.updateSelection()
        }
        updateSelection()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isSelected: Bool { didSet { updateSelection() } }
    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.7 : 1 } }

    private func updateSelection() {
        backgroundColor = isSelected ? FinLitTheme.accentSoft : FinLitTheme.surface
        layer.borderColor = (isSelected ? FinLitTheme.accent : FinLitTheme.outline).resolvedColor(with: traitCollection).cgColor
        name.textColor = isSelected ? FinLitTheme.accent : .label
        check.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle")
        check.tintColor = isSelected ? FinLitTheme.accent : .tertiaryLabel
        accessibilityTraits = isSelected ? [.button, .selected] : [.button]
    }
}

/// A code-drawn preview stays sharp at any display scale and uses no assets.
private final class AppearancePreviewView: UIView {
    private let choice: AppearanceChoice
    init(choice: AppearanceChoice) { self.choice = choice; super.init(frame: .zero); isOpaque = false }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        func sample(dark: Bool) {
            (dark ? UIColor(red: 0.045, green: 0.055, blue: 0.08, alpha: 1) : UIColor(red: 0.94, green: 0.95, blue: 0.98, alpha: 1)).setFill()
            context.fill(rect)
            (dark ? UIColor.white.withAlphaComponent(0.10) : UIColor.white).setFill()
            UIBezierPath(roundedRect: rect.insetBy(dx: 7, dy: 9), cornerRadius: 7).fill()
            FinLitTheme.buttonFill.setFill()
            UIBezierPath(roundedRect: CGRect(x: 14, y: 17, width: max(rect.width - 28, 1), height: 13), cornerRadius: 4).fill()
            (dark ? UIColor(red: 0.63, green: 0.67, blue: 1, alpha: 1) : FinLitTheme.buttonFill.withAlphaComponent(0.55)).setFill()
            for (index, height) in [10.0, 18.0, 14.0, 25.0].enumerated() {
                let width = max((rect.width - 40) / 4, 3)
                let x = 14 + CGFloat(index) * (width + 4)
                UIBezierPath(roundedRect: CGRect(x: x, y: 60 - CGFloat(height), width: width, height: CGFloat(height)), cornerRadius: 2).fill()
            }
        }
        sample(dark: choice == .dark)
        if choice == .system {
            context.saveGState()
            context.clip(to: CGRect(x: rect.midX, y: 0, width: rect.width / 2, height: rect.height))
            sample(dark: true)
            context.restoreGState()
        }
    }
}
