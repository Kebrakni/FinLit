import UIKit

final class AllTransactionsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    // MARK: - Filter

    enum Filter: Int, CaseIterable {
        case all = 0, income, expense, purchases, transfers, replenishment, withdrawals, others

        var title: String {
            switch self {
            case .all:           return L10n.text("Все")
            case .income:        return L10n.text("Доходы")
            case .expense:       return L10n.text("Расходы")
            case .purchases:     return L10n.text("Покупки")
            case .transfers:     return L10n.text("Переводы")
            case .replenishment: return L10n.text("Пополнения")
            case .withdrawals:   return L10n.text("Снятия")
            case .others:        return L10n.text("Другое")
            }
        }
    }

    // MARK: - State

    private var all: [Transaction]
    private var filtered: [Transaction] = []
    private var selectedFilter: Filter = .all

    // MARK: - UI

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let filterScrollView = UIScrollView()
    private let filterStack = UIStackView()
    private var filterButtons: [UIButton] = []

    private lazy var dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = L10n.locale
        df.dateFormat = "dd.MM.yyyy"
        return df
    }()

    private lazy var numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return f
    }()

    // MARK: - Init

    init(transactions: [Transaction]) {
        self.all = transactions.sorted { $0.date > $1.date }
        self.filtered = self.all
        super.init(nibName: nil, bundle: nil)
        title = L10n.text("Все операции")
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FinLitTheme.background
        let column = view.contentColumn(in: view.safeAreaLayoutGuide)
        setupFilterBar(in: column)
        setupTableView()
    }

    // MARK: - Setup

    private func setupFilterBar(in column: UILayoutGuide) {
        filterScrollView.translatesAutoresizingMaskIntoConstraints = false
        filterScrollView.showsHorizontalScrollIndicator = false
        filterScrollView.contentInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)

        filterStack.translatesAutoresizingMaskIntoConstraints = false
        filterStack.axis = .horizontal
        filterStack.spacing = 8
        filterStack.alignment = .center

        for filter in Filter.allCases {
            let btn = UIButton(type: .system)
            btn.setTitle(filter.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            btn.layer.cornerRadius = 16
            btn.layer.cornerCurve = .continuous
            btn.layer.borderWidth = 0
            var configuration = UIButton.Configuration.plain()
            configuration.title = filter.title
            configuration.contentInsets = .init(top: 8, leading: 15, bottom: 8, trailing: 15)
            btn.configuration = configuration
            btn.tag = filter.rawValue
            btn.addTarget(self, action: #selector(filterTapped(_:)), for: .touchUpInside)
            filterStack.addArrangedSubview(btn)
            filterButtons.append(btn)
        }

        filterScrollView.addSubview(filterStack)
        view.addSubview(filterScrollView)

        NSLayoutConstraint.activate([
            filterScrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            filterScrollView.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            filterScrollView.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            filterScrollView.heightAnchor.constraint(equalToConstant: 40),

            filterStack.topAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.topAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.bottomAnchor),
            filterStack.leadingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.trailingAnchor),
            filterStack.heightAnchor.constraint(equalTo: filterScrollView.frameLayoutGuide.heightAnchor),
        ])

        updateFilterStyles()
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorStyle = .none
        tableView.backgroundColor = .clear
        tableView.showsVerticalScrollIndicator = false
        tableView.register(TransactionCell.self, forCellReuseIdentifier: "TxCell")

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: filterScrollView.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: filterScrollView.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: filterScrollView.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - Filter actions

    @objc private func filterTapped(_ sender: UIButton) {
        selectedFilter = Filter(rawValue: sender.tag) ?? .all
        applyFilter()
        updateFilterStyles()
    }

    private func applyFilter() {
        filtered = all.filter { tx in
            let text = tx.details.lowercased()
            switch selectedFilter {
            case .all:           return true
            case .income:        return tx.amount > 0
            case .expense:       return tx.amount < 0
            case .purchases:     return text.hasPrefix("purchases ")
            case .transfers:     return text.hasPrefix("transfers ")
            case .replenishment: return text.hasPrefix("replenishment ")
            case .withdrawals:   return text.hasPrefix("withdrawals ")
            case .others:        return text.hasPrefix("others ")
            }
        }
        tableView.reloadData()
    }

    private func updateFilterStyles() {
        for btn in filterButtons {
            let filter = Filter(rawValue: btn.tag) ?? .all
            let isSelected = filter == selectedFilter
            UIView.animate(withDuration: 0.15) {
                btn.backgroundColor = isSelected ? FinLitTheme.buttonFill : FinLitTheme.surface
                btn.setTitleColor(isSelected ? .white : .secondaryLabel, for: .normal)
                btn.configuration?.baseForegroundColor = isSelected ? .white : .secondaryLabel
                btn.layer.shadowColor = UIColor.black.cgColor
                btn.layer.shadowOpacity = isSelected ? 0.15 : 0.04
                btn.layer.shadowRadius = isSelected ? 8 : 4
                btn.layer.shadowOffset = CGSize(width: 0, height: 3)
            }
        }
    }

    // MARK: - TableView

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filtered.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TxCell", for: indexPath) as! TransactionCell
        let tx = filtered[indexPath.row]
        cell.configure(with: tx, date: dateFormatter.string(from: tx.date), amount: formattedAmount(tx.amount))
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        80
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let transaction = filtered[indexPath.row]
        let editor = TransactionEditorViewController(transaction: transaction) { [weak self] updated in
            guard let self,
                  let index = self.all.firstIndex(where: { $0.id == updated.id }) else { return }
            self.all[index] = updated
            self.applyFilter()
        }
        let navigation = UINavigationController(rootViewController: editor)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 28
        }
        present(navigation, animated: true)
    }

    // MARK: - Formatting

    private func formattedAmount(_ value: Double) -> String {
        let s = numberFormatter.string(from: NSNumber(value: abs(value))) ?? "0"
        return "\(value < 0 ? "-" : "+")\(s) ₸"
    }
}
