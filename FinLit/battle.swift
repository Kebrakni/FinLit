// battle.swift
// Полностью заменяет существующий файл.
// Добавляет Firebase-баттл: создание комнаты, вход по коду, real-time лидерборд.

import UIKit
import FirebaseFirestore

// MARK: - Model


// MARK: - BattleCell

final class BattleCell: UITableViewCell {

    private let cardView      = UIView()
    private let avatarView    = UIView()
    private let avatarLabel   = UILabel()
    private let rankLabel     = UILabel()
    private let nameLabel     = UILabel()
    private let amountLabel   = UILabel()
    private let progressBar   = UIProgressView(progressViewStyle: .default)
    private let progressLabel = UILabel()
    private let statusBadge   = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier); setupUI()
    }
    required init?(coder: NSCoder) { super.init(coder: coder); setupUI() }

    private func setupUI() {
        backgroundColor = .clear; selectionStyle = .none

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = FinLitTheme.surface
        cardView.layer.cornerRadius = 20
        cardView.layer.cornerCurve = .continuous
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.055
        cardView.layer.shadowRadius = 10
        cardView.layer.shadowOffset = CGSize(width: 0, height: 5)

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        avatarView.layer.cornerRadius = 24; avatarView.clipsToBounds = true

        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.font = .systemFont(ofSize: 18, weight: .bold)
        avatarLabel.textColor = .white; avatarLabel.textAlignment = .center

        rankLabel.translatesAutoresizingMaskIntoConstraints = false
        rankLabel.font = .systemFont(ofSize: 22); rankLabel.textAlignment = .center

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = .systemFont(ofSize: 16, weight: .semibold); nameLabel.textColor = .label

        amountLabel.translatesAutoresizingMaskIntoConstraints = false
        amountLabel.font = .systemFont(ofSize: 15, weight: .bold); amountLabel.textAlignment = .right

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.layer.cornerRadius = 3; progressBar.clipsToBounds = true
        progressBar.trackTintColor = .systemFill

        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        progressLabel.font = .systemFont(ofSize: 12); progressLabel.textColor = .secondaryLabel

        statusBadge.translatesAutoresizingMaskIntoConstraints = false
        statusBadge.font = .systemFont(ofSize: 11, weight: .semibold)
        statusBadge.layer.cornerRadius = 8; statusBadge.clipsToBounds = true
        statusBadge.textAlignment = .center

        avatarView.addSubview(avatarLabel)
        cardView.addSubview(rankLabel)
        cardView.addSubview(avatarView)
        cardView.addSubview(nameLabel)
        cardView.addSubview(statusBadge)
        cardView.addSubview(amountLabel)
        cardView.addSubview(progressBar)
        cardView.addSubview(progressLabel)
        contentView.addSubview(cardView)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            rankLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 10),
            rankLabel.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            rankLabel.widthAnchor.constraint(equalToConstant: 32),

            avatarView.leadingAnchor.constraint(equalTo: rankLabel.trailingAnchor, constant: 6),
            avatarView.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 48),
            avatarView.heightAnchor.constraint(equalToConstant: 48),

            avatarLabel.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor),
            avatarLabel.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),

            nameLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: amountLabel.leadingAnchor, constant: -8),

            statusBadge.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            statusBadge.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            statusBadge.heightAnchor.constraint(equalToConstant: 18),
            statusBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 60),

            amountLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 14),
            amountLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            amountLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),

            progressBar.topAnchor.constraint(equalTo: statusBadge.bottomAnchor, constant: 8),
            progressBar.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            progressBar.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            progressBar.heightAnchor.constraint(equalToConstant: 6),

            progressLabel.topAnchor.constraint(equalTo: progressBar.bottomAnchor, constant: 4),
            progressLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            progressLabel.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -12),
        ])
    }

    func configure(participant: BattleParticipant, rank: Int, isMe: Bool) {
        switch rank {
        case 1:
            rankLabel.text = nil
            let img = UIImage(systemName: "medal.fill")
            let attachment = NSTextAttachment()
            attachment.image = img?.withTintColor(.systemYellow, renderingMode: .alwaysOriginal)
            attachment.bounds = CGRect(x: 0, y: -4, width: 22, height: 22)
            rankLabel.attributedText = NSAttributedString(attachment: attachment)
        case 2:
            rankLabel.text = nil
            let img = UIImage(systemName: "medal.fill")
            let attachment = NSTextAttachment()
            attachment.image = img?.withTintColor(.systemGray2, renderingMode: .alwaysOriginal)
            attachment.bounds = CGRect(x: 0, y: -4, width: 22, height: 22)
            rankLabel.attributedText = NSAttributedString(attachment: attachment)
        case 3:
            rankLabel.text = nil
            let img = UIImage(systemName: "medal.fill")
            let attachment = NSTextAttachment()
            attachment.image = img?.withTintColor(.systemOrange, renderingMode: .alwaysOriginal)
            attachment.bounds = CGRect(x: 0, y: -4, width: 22, height: 22)
            rankLabel.attributedText = NSAttributedString(attachment: attachment)
        default:
            rankLabel.attributedText = nil
            rankLabel.text = "\(rank)"
        }

        nameLabel.text = isMe ? L10n.text("{0} (Ты)", String(describing: participant.name)) : participant.name

        let initials = participant.name
            .components(separatedBy: " ")
            .compactMap { $0.first.map { String($0) } }
            .prefix(2).joined().uppercased()
        avatarLabel.text = initials.isEmpty ? "?" : initials

        let colors: [UIColor] = [.systemYellow, .systemGray2, .systemOrange, .systemBlue, .systemPurple, .systemTeal]
        avatarView.backgroundColor = colors[(rank - 1) % colors.count]

        let isNeg = participant.savedAmount < 0
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2
        f.locale = L10n.locale
        let pct = participant.progress * 100
        amountLabel.text = String(format: "%.0f%%", pct)
        amountLabel.textColor = isMe ? FinLitTheme.accent : (isNeg ? .systemRed : .systemGreen)

        let reachedGoal = participant.progress >= 1
        let badgeSymbol = reachedGoal
            ? "checkmark.circle.fill"
            : (isNeg ? "arrow.counterclockwise" : "flag.fill")
        let badgeImg = UIImage(systemName: badgeSymbol)?.withRenderingMode(.alwaysOriginal)
            .withTintColor(reachedGoal ? FinLitTheme.accent : (isNeg ? .systemOrange : .systemGreen))
        let badgeAttachment = NSTextAttachment()
        badgeAttachment.image = badgeImg
        badgeAttachment.bounds = CGRect(x: 0, y: -3, width: 14, height: 14)
        let badgeAttr = NSMutableAttributedString(string: "  ")
        badgeAttr.append(NSAttributedString(attachment: badgeAttachment))
        let badgeText = reachedGoal ? L10n.text(" цель достигнута  ") : (isNeg ? L10n.text(" начинаем заново  ") : L10n.text(" личная цель  "))
        badgeAttr.append(NSAttributedString(string: badgeText))
        statusBadge.attributedText = badgeAttr
        let badgeColor = reachedGoal ? FinLitTheme.accent : (isNeg ? UIColor.systemOrange : .systemGreen)
        statusBadge.backgroundColor = badgeColor.withAlphaComponent(0.15)
        statusBadge.textColor = badgeColor

        progressBar.setProgress(Float(participant.progress), animated: true)
        progressBar.progressTintColor = isMe ? FinLitTheme.accent : (isNeg ? .systemRed : .systemGreen)

        let savedStr = f.string(from: NSNumber(value: max(participant.savedAmount, 0))) ?? "0"
        let targetStr = f.string(from: NSNumber(value: participant.targetAmount)) ?? "0"
        progressLabel.text = L10n.text("{0} из {1} ₸", String(describing: savedStr), String(describing: targetStr))

        cardView.layer.borderWidth = isMe ? 2 : 0
        cardView.layer.borderColor = FinLitTheme.accent.cgColor
    }
}

// MARK: - BattleViewController

final class BattleViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    // MARK: State

    private var myUid: String {
        if let uid = UserDefaults.standard.string(forKey: "battle_uid") { return uid }
        let uid = UUID().uuidString
        UserDefaults.standard.set(uid, forKey: "battle_uid")
        return uid
    }

    private var myName: String {
        UserDefaults.standard.string(forKey: "battle_my_name") ?? L10n.text("Я")
    }

    private var currentRoomId: String? {
        get { UserDefaults.standard.string(forKey: "battle_room_id") }
        set { UserDefaults.standard.set(newValue, forKey: "battle_room_id") }
    }

    // Участники для таблицы (из Firebase)
    private var sorted: [BattleParticipant] = []
    // Локальные участники (резерв если Firebase недоступен)
    private var localParticipants: [BattleParticipant] = []

    private var firestoreListener: ListenerRegistration?
    private lazy var db = Firestore.firestore()
    private lazy var roomStore = BattleRoomStore(db: db)
    private var isLeavingRoom = false

    // MARK: UI

    private let tableView       = UITableView(frame: .zero, style: .plain)
    private let headerContainer = UIView()
    private let trophyLabel     = UILabel()
    private let subtitleLabel   = UILabel()
    private let myStatsCard     = UIView()
    private let myNetLabel      = UILabel()
    private let myNetTitle      = UILabel()
    private let myNetHint       = UILabel()
    private let actionButton    = UIButton(type: .system)

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.text("Битва")
        view.backgroundColor = FinLitTheme.background
        setupNav()
        setupUI()
        loadLocalFallback()

        NotificationCenter.default.addObserver(
            self, selector: #selector(onPDFUpdated),
            name: .pdfNetSavingsUpdated, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(onPDFUpdated),
            name: GamificationManager.updatedNotification, object: nil
        )

        // Переподключиться к комнате если была
        if let roomId = currentRoomId {
            subscribeToRoom(roomId)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Обновить свою сумму в Firebase если есть комната
        pushMyAmountIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tableView.fitTableHeader(headerContainer)
    }

    deinit {
        firestoreListener?.remove()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Nav

    private func setupNav() {
        let menuBtn = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"),
            menu: battleMenu()
        )
        navigationItem.rightBarButtonItem = menuBtn
    }

    @objc private func showMenu() {
        let sheet = FinLitFormSheet(
            title: L10n.text("Копить вместе интереснее"),
            detail: L10n.text("Создайте комнату и пригласите друзей или присоединитесь по коду. В рейтинге учитывается процент личной цели."),
            symbol: "person.2.fill", action: L10n.text("Закрыть")
        )
        sheet.sheetPresentationController?.detents = [
            .custom(identifier: .init("battleActions")) { min(630, $0.maximumDetentValue) }, .large()
        ]
        sheet.loadViewIfNeeded()
        sheet.submitButton.addAction(UIAction { [weak sheet] _ in sheet?.finish() }, for: .touchUpInside)
        for (title, symbol, action) in [
            (L10n.text("Создать комнату"), "plus.circle.fill", { [weak self] in self?.didTapCreateRoom() }),
            (L10n.text("У меня есть код"), "rectangle.and.pencil.and.ellipsis", { [weak self] in self?.didTapJoinRoom() })
        ] {
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.tinted()
            config.title = title
            config.image = UIImage(systemName: symbol)
            config.imagePadding = 12
            config.baseForegroundColor = FinLitTheme.accent
            config.cornerStyle = .large
            config.contentInsets = .init(top: 22, leading: 18, bottom: 22, trailing: 18)
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.addAction(UIAction { [weak sheet] _ in sheet?.finish { action() } }, for: .touchUpInside)
            sheet.contentStack.addArrangedSubview(button)
        }
        present(sheet, animated: true)
    }

    private func battleMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: L10n.text("Создать комнату"), image: UIImage(systemName: "plus.circle")) { [weak self] _ in self?.didTapCreateRoom() },
            UIAction(title: L10n.text("Войти по коду"), image: UIImage(systemName: "person.badge.plus")) { [weak self] _ in self?.didTapJoinRoom() },
            UIAction(title: L10n.text("Моё имя"), image: UIImage(systemName: "person.crop.circle")) { [weak self] _ in self?.didTapChangeName() },
            UIAction(title: L10n.text("Скопировать код"), image: UIImage(systemName: "doc.on.doc"), attributes: currentRoomId == nil ? .hidden : []) { [weak self] _ in
                guard let self, let code = self.currentRoomId else { return }
                UIPasteboard.general.string = code
                self.showBanner(L10n.text("Код скопирован"))
            },
            UIAction(title: L10n.text("Покинуть комнату"), image: UIImage(systemName: "rectangle.portrait.and.arrow.right"), attributes: currentRoomId == nil ? [.hidden, .destructive] : .destructive) { [weak self] _ in self?.leaveRoom() }
        ])
    }

    // MARK: - UI Setup

    private func setupUI() {
        trophyLabel.translatesAutoresizingMaskIntoConstraints = false
        let trophyImage = UIImage(systemName: "trophy.fill")
        let trophyAttachment = NSTextAttachment()
        trophyAttachment.image = trophyImage?.withTintColor(.systemYellow, renderingMode: .alwaysOriginal)
        trophyAttachment.bounds = CGRect(x: 0, y: -6, width: 44, height: 44)
        trophyLabel.attributedText = NSAttributedString(attachment: trophyAttachment)
        trophyLabel.textAlignment = .center

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.text = L10n.text("Кто ближе к своей цели?")
        subtitleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        // Карточка "Мой счёт"
        myStatsCard.translatesAutoresizingMaskIntoConstraints = false
        FinLitTheme.styleCard(myStatsCard, radius: 24)

        myNetTitle.translatesAutoresizingMaskIntoConstraints = false
        myNetTitle.text = L10n.text("Твой прогресс в битве")
        myNetTitle.font = .systemFont(ofSize: 13); myNetTitle.textColor = .secondaryLabel

        myNetLabel.translatesAutoresizingMaskIntoConstraints = false
        myNetLabel.font = .monospacedDigitSystemFont(ofSize: 34, weight: .bold)
        myNetLabel.adjustsFontSizeToFitWidth = true
        myNetLabel.minimumScaleFactor = 0.7
        myNetLabel.text = L10n.text("Загрузи PDF →"); myNetLabel.textColor = .secondaryLabel

        myNetHint.translatesAutoresizingMaskIntoConstraints = false
        myNetHint.text = L10n.text("Сравниваем процент личной цели — так честнее при разных доходах")
        myNetHint.font = .systemFont(ofSize: 11); myNetHint.textColor = .secondaryLabel
        myNetHint.numberOfLines = 2

        myStatsCard.addSubview(myNetTitle)
        myStatsCard.addSubview(myNetLabel)
        myStatsCard.addSubview(myNetHint)

        // Кнопка действия (создать/войти)
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        FinLitTheme.configurePrimaryButton(
            actionButton,
            title: L10n.text("Создать или войти в комнату"),
            image: "person.2.fill"
        )
        actionButton.addTarget(self, action: #selector(didTapActionButton), for: .touchUpInside)
        updateActionButton()

        headerContainer.addSubview(trophyLabel)
        headerContainer.addSubview(subtitleLabel)
        headerContainer.addSubview(myStatsCard)
        headerContainer.addSubview(actionButton)
        let rankingLabel = UILabel()
        rankingLabel.translatesAutoresizingMaskIntoConstraints = false
        rankingLabel.text = L10n.text("  Рейтинг по проценту личной цели").trimmingCharacters(in: .whitespaces)
        rankingLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        rankingLabel.textColor = .secondaryLabel
        rankingLabel.numberOfLines = 0
        headerContainer.addSubview(rankingLabel)

        NSLayoutConstraint.activate([
            trophyLabel.topAnchor.constraint(equalTo: headerContainer.topAnchor, constant: 12),
            trophyLabel.centerXAnchor.constraint(equalTo: headerContainer.centerXAnchor),

            subtitleLabel.topAnchor.constraint(equalTo: trophyLabel.bottomAnchor, constant: 4),
            subtitleLabel.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 16),
            subtitleLabel.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -16),

            myStatsCard.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 12),
            myStatsCard.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 16),
            myStatsCard.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -16),

            myNetTitle.topAnchor.constraint(equalTo: myStatsCard.topAnchor, constant: 12),
            myNetTitle.leadingAnchor.constraint(equalTo: myStatsCard.leadingAnchor, constant: 14),

            myNetLabel.topAnchor.constraint(equalTo: myNetTitle.bottomAnchor, constant: 2),
            myNetLabel.leadingAnchor.constraint(equalTo: myStatsCard.leadingAnchor, constant: 14),
            myNetLabel.trailingAnchor.constraint(equalTo: myStatsCard.trailingAnchor, constant: -14),

            myNetHint.topAnchor.constraint(equalTo: myNetLabel.bottomAnchor, constant: 4),
            myNetHint.leadingAnchor.constraint(equalTo: myStatsCard.leadingAnchor, constant: 14),
            myNetHint.trailingAnchor.constraint(equalTo: myStatsCard.trailingAnchor, constant: -14),

            myNetHint.bottomAnchor.constraint(equalTo: myStatsCard.bottomAnchor, constant: -18),

            actionButton.topAnchor.constraint(equalTo: myStatsCard.bottomAnchor, constant: 12),
            actionButton.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 16),
            actionButton.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -16),
            rankingLabel.topAnchor.constraint(equalTo: actionButton.bottomAnchor, constant: 16),
            rankingLabel.leadingAnchor.constraint(equalTo: actionButton.leadingAnchor),
            rankingLabel.trailingAnchor.constraint(equalTo: actionButton.trailingAnchor),
            rankingLabel.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -8),
        ])

        // TableView
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self; tableView.delegate = self
        tableView.register(BattleCell.self, forCellReuseIdentifier: "BattleCell")
        tableView.separatorStyle = .none; tableView.backgroundColor = .clear

        view.addSubview(tableView)
        let column = view.contentColumn(in: view.safeAreaLayoutGuide)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - Firebase: Create Room

    @objc private func didTapCreateRoom() {
        let sheet = FinLitInputSheet(
            title: L10n.text("Своя команда"),
            detail: L10n.text("У каждого своя цель. В рейтинге вы сравниваете прогресс к ней — в процентах."),
            symbol: "trophy.fill", action: L10n.text("Создать комнату"), fieldTitle: L10n.text("Ваша цель в битве · ₸"),
            placeholder: "350 000", value: String(format: "%.2f", AppStorage.shared.loadGoal().targetAmount).replacingOccurrences(of: ".00", with: ""), amount: true
        )
        sheet.onSubmit = { [weak self] sheet in
            guard let self else { return }
            guard let goal = FinLitDisplay.amount(sheet.field.input.text) else {
                sheet.showError(L10n.text("Укажите сумму цели больше нуля."))
                return
            }
            sheet.showError(nil)
            sheet.setLoading(true)
            sheet.view.endEditing(true)

            let roomId = self.makeRoomCode()
            self.roomStore.enter(code: roomId, member: self.memberPayload(target: goal), creating: true, previousCode: self.currentRoomId) { error in
                if let error {
                    sheet.setLoading(false)
                    sheet.showError(error.localizedDescription); return
                }
                self.rememberBattleTarget(goal, code: roomId)
                self.currentRoomId = roomId
                self.subscribeToRoom(roomId)
                self.updateActionButton()
                // Запланировать еженедельные напоминания
                BattleNotificationManager.shared.requestPermissionAndSchedule()

                // Покажем код чтобы поделиться
                sheet.finish { self.presentRoomInvite(roomId) }
            }
        }
        present(sheet, animated: true)
    }

    private func presentRoomInvite(_ code: String) {
        let sheet = FinLitFormSheet(
            title: L10n.text("Команда готова"), detail: L10n.text("Отправьте код друзьям. Они смогут присоединиться к вашей битве через «Войти по коду»."),
            symbol: "checkmark.seal.fill", action: L10n.text("Скопировать код"), actionSymbol: "doc.on.doc"
        )
        sheet.sheetPresentationController?.detents = [
            .custom(identifier: .init("roomInvite")) { min(580, $0.maximumDetentValue) }, .large()
        ]
        sheet.loadViewIfNeeded()
        let label = UILabel()
        label.text = code
        label.font = .monospacedSystemFont(ofSize: 38, weight: .bold)
        label.textAlignment = .center
        label.textColor = FinLitTheme.accent
        label.backgroundColor = FinLitTheme.accentSoft
        label.layer.cornerRadius = 22
        label.clipsToBounds = true
        label.heightAnchor.constraint(equalToConstant: 100).isActive = true
        sheet.contentStack.addArrangedSubview(label)
        sheet.submitButton.addAction(UIAction { [weak sheet] _ in
            UIPasteboard.general.string = code
            sheet?.finish()
        }, for: .touchUpInside)
        present(sheet, animated: true)
    }

    // MARK: - Firebase: Join Room

    @objc private func didTapJoinRoom() {
        let sheet = FinLitInputSheet(
            title: L10n.text("Вместе к цели"), detail: L10n.text("Введите шестизначный код, которым поделился друг."),
            symbol: "person.badge.plus", action: L10n.text("Присоединиться"), fieldTitle: L10n.text("Код комнаты"), placeholder: "ABC234"
        )
        sheet.field.input.autocapitalizationType = .allCharacters
        sheet.field.input.autocorrectionType = .no
        sheet.field.input.font = .monospacedSystemFont(ofSize: 30, weight: .bold)
        sheet.onSubmit = { [weak self] sheet in
            guard let self else { return }
            let code = (sheet.field.input.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            guard code.count == 6, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
                sheet.showError(L10n.text("Код состоит из 6 латинских букв и цифр.")); return
            }
            sheet.showError(nil)
            sheet.setLoading(true)
            sheet.view.endEditing(true)

            self.roomStore.enter(code: code, member: self.memberPayload(target: self.battleTarget(for: code)), creating: false, previousCode: self.currentRoomId) { error in
                if let error {
                    sheet.setLoading(false)
                    sheet.showError(error.localizedDescription); return
                }
                self.currentRoomId = code
                self.subscribeToRoom(code)
                self.updateActionButton()
                BattleNotificationManager.shared.requestPermissionAndSchedule()
                sheet.finish { self.showBanner(L10n.text("Ты в комнате {0}!", String(describing: code))) }
            }
        }
        present(sheet, animated: true)
    }

    // MARK: - Firebase: Real-time listener

    private func subscribeToRoom(_ roomId: String) {
        firestoreListener?.remove()
        firestoreListener = db.collection("battleRooms").document(roomId)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    print("Firestore listener error: \(error)")
                    return
                }
                guard let data = snapshot?.data(),
                      let room = FirebaseBattleRoom.fromDict(roomId, data)
                else { return }

                self.sorted = room.toParticipants()
                DispatchQueue.main.async {
                    self.tableView.reloadData()
                    self.updateMyCardFromRoom(room)

                    // Уведомить если соперник обновил счёт
                    for member in room.members {
                        guard let uid   = member["uid"]   as? String,
                              let name  = member["name"]  as? String,
                              uid != self.myUid
                        else { continue }
                        let saved = (member["saved"] as? NSNumber)?.doubleValue
                            ?? member["saved"] as? Double
                            ?? 0
                        let key = "last_known_\(uid)"
                        let prev = UserDefaults.standard.double(forKey: key)
                        if prev != saved && prev != 0 {
                            BattleNotificationManager.shared.notifyOpponentUpdated(
                                opponentName: name, newAmount: saved
                            )
                        }
                        UserDefaults.standard.set(saved, forKey: key)
                    }
                }
            }
    }

    // MARK: - Push my amount to Firebase

    private func pushMyAmountIfNeeded() {
        guard !isLeavingRoom else { return }
        guard let roomId = currentRoomId else {
            // Нет Firebase комнаты — обновляем локально
            loadLocalFallback()
            return
        }
        let saved = AppStorage.shared.loadCombinedSavings()
        let personalTarget = battleTarget(for: roomId)
        roomStore.update(code: roomId, member: memberPayload(target: personalTarget)) { [weak self] error in
            guard let self, self.currentRoomId == roomId, !self.isLeavingRoom, let error else { return }
            self.showBanner(L10n.text("Не удалось обновить счёт: {0}", String(describing: error.localizedDescription)))
        }

        updateMyCard(net: saved, target: personalTarget)
    }

    // MARK: - Leave Room

    private func leaveRoom() {
        guard let roomId = currentRoomId, !isLeavingRoom else { return }
        isLeavingRoom = true
        roomStore.leave(code: roomId, uid: myUid) { [weak self] error in
            guard let self else { return }
            self.isLeavingRoom = false
            if let error { self.showAlert(L10n.text("Не удалось выйти"), error.localizedDescription); return }
            guard self.currentRoomId == roomId else { return }
            self.firestoreListener?.remove()
            self.currentRoomId = nil
            self.sorted = []
            BattleNotificationManager.shared.cancelAllReminders()
            self.tableView.reloadData()
            self.updateActionButton()
            self.loadLocalFallback()
            self.showBanner(L10n.text("Ты покинул комнату"))
        }
    }

    private func memberPayload(target: Double) -> [String: Any] {
        ["uid": myUid, "name": myName, "saved": AppStorage.shared.loadCombinedSavings(),
         "target": target, "updatedAt": Timestamp(date: Date())]
    }

    private func battleTarget(for code: String) -> Double {
        let saved = UserDefaults.standard.double(forKey: "battle_target_\(code)")
        return saved.isFinite && saved > 0 ? saved : AppStorage.shared.loadGoal().targetAmount
    }

    private func rememberBattleTarget(_ value: Double, code: String) {
        let key = "battle_target_\(code)"
        if abs(value - AppStorage.shared.loadGoal().targetAmount) > 0.001 { UserDefaults.standard.set(value, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }

    // MARK: - Local fallback (как было раньше)

    private func loadLocalFallback() {
        localParticipants = AppStorage.shared.loadBattleParticipants()
        let goal = AppStorage.shared.loadGoal()
        let saved = AppStorage.shared.loadCombinedSavings()
        let myId = "me_local"

        if let idx = localParticipants.firstIndex(where: { $0.id == myId }) {
            localParticipants[idx].savedAmount  = saved
            localParticipants[idx].targetAmount = goal.targetAmount
            localParticipants[idx].name         = myName
        } else {
            localParticipants.insert(
                BattleParticipant(id: myId, name: myName, savedAmount: saved,
                                  targetAmount: goal.targetAmount, joinedAt: Date()), at: 0
            )
        }
        AppStorage.shared.saveBattleParticipants(localParticipants)

        // Показываем локальных только если нет Firebase комнаты
        if currentRoomId == nil {
            sorted = localParticipants.sorted {
                if abs($0.progress - $1.progress) > 0.0001 {
                    return $0.progress > $1.progress
                }
                return $0.savedAmount > $1.savedAmount
            }
            tableView.reloadData()
        }
        updateMyCard(net: saved, target: goal.targetAmount)
    }

    @objc private func onPDFUpdated() {
        pushMyAmountIfNeeded()
    }

    // MARK: - UI Helpers

    private func updateMyCard(net: Double, target: Double? = nil) {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2
        f.locale = L10n.locale
        let isNeg  = net < 0
        let personalTarget = max(target ?? AppStorage.shared.loadGoal().targetAmount, 1)
        let progress = min(max(net / personalTarget, 0), 1)
        let savedStr = f.string(from: NSNumber(value: max(net, 0))) ?? "0"
        let targetStr = f.string(from: NSNumber(value: personalTarget)) ?? "0"

        myNetLabel.text = String(format: L10n.text("%.0f%% цели"), progress * 100)
        myNetLabel.textColor = isNeg ? .systemOrange : FinLitTheme.accent
        myNetHint.text = L10n.text("{0} из {1} ₸ • выписка + добавлено вручную", String(describing: savedStr), String(describing: targetStr))

        myStatsCard.backgroundColor = FinLitTheme.surface
        view.setNeedsLayout()
    }

    private func updateMyCardFromRoom(_ room: FirebaseBattleRoom) {
        let me = room.members.first { $0["uid"] as? String == myUid }
        let saved = (me?["saved"] as? NSNumber)?.doubleValue
            ?? me?["saved"] as? Double
            ?? 0
        let target = (me?["target"] as? NSNumber)?.doubleValue
            ?? me?["target"] as? Double
            ?? room.goalAmount
        updateMyCard(net: saved, target: target)
    }

    private func updateActionButton() {
        navigationItem.rightBarButtonItem?.menu = battleMenu()
        let title: String
        if currentRoomId == nil {
            title = L10n.text("Создать или войти в комнату")
        } else {
            title = L10n.text("Пригласить друга")
        }
        actionButton.configuration?.title = title
        view.setNeedsLayout()
    }

    @objc private func didTapActionButton() {
        if currentRoomId == nil {
            showMenu()
        } else if let code = currentRoomId {
            presentRoomInvite(code)
        }
    }

    @objc private func didTapChangeName() {
        let sheet = FinLitInputSheet(
            title: L10n.text("Как вас узнают"), detail: L10n.text("Это имя увидят друзья в рейтинге комнаты."),
            symbol: "person.crop.circle.fill", action: L10n.text("Сохранить имя"), fieldTitle: L10n.text("Имя в битве"),
            placeholder: L10n.text("Ваше имя"), value: myName
        )
        sheet.field.input.autocapitalizationType = .words
        sheet.onSubmit = { [weak self] sheet in
            guard let self else { return }
            let name = (sheet.field.input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 40 else {
                sheet.showError(L10n.text("Введите имя от 1 до 40 символов.")); return
            }
            UserDefaults.standard.set(name, forKey: "battle_my_name")
            self.pushMyAmountIfNeeded()
            sheet.finish { self.showBanner(L10n.text("Имя обновлено: {0}", String(describing: name))) }
        }
        present(sheet, animated: true)
    }

    // MARK: - Make room code

    private func makeRoomCode() -> String {
        let chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        return String((0..<6).map { _ in chars.randomElement()! })
    }

    // MARK: - TableView

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sorted.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "BattleCell", for: indexPath) as! BattleCell
        let p = sorted[indexPath.row]
        let isMe = (currentRoomId != nil) ? (p.id == myUid) : (p.id == "me_local")
        cell.configure(participant: p, rank: indexPath.row + 1, isMe: isMe)
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { 110 }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let p = sorted[indexPath.row]
        let isMe = (currentRoomId != nil) ? (p.id == myUid) : (p.id == "me_local")
        guard !isMe, currentRoomId == nil else { return nil } // удалять можно только в локальном режиме

        let del = UIContextualAction(style: .destructive, title: L10n.text("Удалить")) { [weak self] _, _, done in
            guard let self else { return }
            self.localParticipants.removeAll { $0.id == p.id }
            AppStorage.shared.saveBattleParticipants(self.localParticipants)
            self.loadLocalFallback()
            done(true)
        }
        del.image = UIImage(systemName: "trash")
        return UISwipeActionsConfiguration(actions: [del])
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }

    // MARK: - Banners / Alerts

    private func showBanner(_ text: String, color: UIColor = .systemGreen) {
        let b = UIView(); b.backgroundColor = color; b.layer.cornerRadius = 12
        b.translatesAutoresizingMaskIntoConstraints = false
        let l = UILabel(); l.text = text; l.textColor = .white
        l.font = .systemFont(ofSize: 14, weight: .semibold); l.numberOfLines = 0
        l.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(l); view.addSubview(b)
        NSLayoutConstraint.activate([
            b.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            b.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            b.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            l.topAnchor.constraint(equalTo: b.topAnchor, constant: 12),
            l.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -12),
            l.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 16),
            l.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -16),
        ])
        b.alpha = 0
        UIView.animate(withDuration: 0.3) { b.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            UIView.animate(withDuration: 0.3) { b.alpha = 0 } completion: { _ in b.removeFromSuperview() }
        }
    }

    private func showAlert(_ t: String, _ m: String) {
        present(FinLitNoticeSheet(title: t, detail: m), animated: true)
    }
}
