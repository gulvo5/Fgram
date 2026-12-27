import AsyncDisplayKit
import Display
import FgramCore
import FgramPluginEngine
import UIKit

/// Monochrome JavaScriptCore Plugins & Catalog manager screen.
public final class FgramPluginsController: ViewController {
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let backButton = UIButton(type: .system)
    private let headerLabel = UILabel()
    private let statusLabel = UILabel()
    private let catalogField = UITextField()
    private let keyField = UITextField()
    private let listStack = UIStackView()
    private var entries: [FgramCatalogEntry] = []

    public init() {
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .default
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func displayNodeDidLoad() {
        super.displayNodeDidLoad()
        self.setupUI()
        self.applyPalette()
        self.refreshCatalog()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let topInset = max(layout.safeInsets.top, layout.statusBarHeight ?? 20.0)
        self.scrollView.frame = CGRect(origin: .zero, size: layout.size)
        self.scrollView.contentInset = UIEdgeInsets(top: topInset + 8.0, left: 0, bottom: max(layout.safeInsets.bottom, 24.0), right: 0)
        self.scrollView.scrollIndicatorInsets = self.scrollView.contentInset
    }

    private func palette() -> FgramMonochromePalette {
        return FgramMonochromePalette.resolve(
            style: FgramSettingsStore.shared.current().themeStyle,
            interfaceStyle: self.traitCollection.userInterfaceStyle
        )
    }

    private func setupUI() {
        self.scrollView.alwaysBounceVertical = true
        self.displayNode.view.addSubview(self.scrollView)

        self.contentStack.axis = .vertical
        self.contentStack.spacing = 12
        self.contentStack.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView.addSubview(self.contentStack)

        NSLayoutConstraint.activate([
            self.contentStack.topAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.topAnchor, constant: 4),
            self.contentStack.leadingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            self.contentStack.trailingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            self.contentStack.bottomAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
        ])

        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 12
        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        self.backButton.layer.cornerRadius = 18
        self.backButton.layer.borderWidth = 1.0
        self.backButton.translatesAutoresizingMaskIntoConstraints = false
        self.backButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.heightAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.addTarget(self, action: #selector(self.handleBack), for: .touchUpInside)

        self.headerLabel.text = "Плагины (JavaScriptCore)"
        self.headerLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        headerRow.addArrangedSubview(self.backButton)
        headerRow.addArrangedSubview(self.headerLabel)
        self.contentStack.addArrangedSubview(headerRow)

        let settings = FgramSettingsStore.shared.current().plugins
        let configCard = UIStackView()
        configCard.axis = .vertical
        configCard.spacing = 10
        configCard.isLayoutMarginsRelativeArrangement = true
        configCard.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        configCard.layer.cornerRadius = 20
        configCard.layer.cornerCurve = .continuous
        configCard.layer.borderWidth = 1.0

        self.catalogField.text = settings.catalogUrl
        self.catalogField.placeholder = "URL catalog.json"
        self.catalogField.borderStyle = .roundedRect
        self.catalogField.autocapitalizationType = .none
        self.catalogField.autocorrectionType = .no

        self.keyField.text = settings.serverApiKey
        self.keyField.placeholder = "API ключ сервера (опционально)"
        self.keyField.isSecureTextEntry = true
        self.keyField.borderStyle = .roundedRect
        self.keyField.autocapitalizationType = .none

        let refreshButton = UIButton(type: .system)
        refreshButton.setTitle("Обновить каталог", for: .normal)
        refreshButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        refreshButton.layer.cornerRadius = 12
        refreshButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        refreshButton.addTarget(self, action: #selector(self.handleRefresh), for: .touchUpInside)
        refreshButton.tag = 901

        self.statusLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        self.statusLabel.numberOfLines = 0
        self.statusLabel.text = "Загрузка каталога…"

        configCard.addArrangedSubview(self.catalogField)
        configCard.addArrangedSubview(self.keyField)
        configCard.addArrangedSubview(refreshButton)
        configCard.addArrangedSubview(self.statusLabel)
        configCard.tag = 902
        self.contentStack.addArrangedSubview(configCard)

        self.listStack.axis = .vertical
        self.listStack.spacing = 10
        self.contentStack.addArrangedSubview(self.listStack)
    }

    private func applyPalette() {
        let p = self.palette()
        self.displayNode.backgroundColor = p.background
        self.scrollView.backgroundColor = p.background
        self.headerLabel.textColor = p.primaryText
        self.statusLabel.textColor = p.secondaryText
        self.backButton.backgroundColor = p.cardSurface
        self.backButton.tintColor = p.primaryText
        self.backButton.layer.borderColor = p.hairlineBorder.cgColor

        if let configCard = self.contentStack.viewWithTag(902) {
            configCard.backgroundColor = p.cardSurface
            configCard.layer.borderColor = p.hairlineBorder.cgColor
        }
        if let btn = self.contentStack.viewWithTag(901) as? UIButton {
            btn.backgroundColor = p.accent
            btn.setTitleColor(p.accentForeground, for: .normal)
        }
        self.setStatusBarStyle(p.isDark ? .White : .Black, animated: false)
    }

    @objc private func handleBack() {
        self.dismiss(completion: nil)
    }

    @objc private func handleRefresh() {
        FgramSettingsStore.shared.update { settings in
            settings.plugins.catalogUrl = self.catalogField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? settings.plugins.catalogUrl
            settings.plugins.serverApiKey = self.keyField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        self.refreshCatalog()
    }

    private func refreshCatalog() {
        let pSettings = FgramSettingsStore.shared.current().plugins
        self.statusLabel.text = "Загрузка каталога…"
        FgramCatalogClient.fetchCatalog(urlString: pSettings.catalogUrl, apiKey: pSettings.serverApiKey) { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(catalog):
                self.entries = catalog.plugins
                self.statusLabel.text = "Доступно плагинов: \(catalog.plugins.count)"
                self.renderEntries()
            case let .failure(error):
                self.statusLabel.text = "Ошибка каталога: \(error.localizedDescription)"
            }
        }
    }

    private func renderEntries() {
        for sub in self.listStack.arrangedSubviews {
            self.listStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        let p = self.palette()
        let enabledIds = Set(FgramSettingsStore.shared.current().plugins.enabledPluginIds)
        for entry in self.entries {
            let isInstalled = enabledIds.contains(entry.id)
            let tile = FgramBentoTileView(
                title: "\(entry.name) · v\(entry.version)",
                subtitle: "\(entry.author) — \(entry.description)",
                symbolName: "puzzlepiece.extension",
                hasToggle: true,
                isOn: isInstalled,
                onToggle: { [weak self] enabled in
                    self?.toggleEntry(entry, enabled: enabled)
                }
            )
            tile.applyPalette(p)
            self.listStack.addArrangedSubview(tile)
        }
    }

    private func toggleEntry(_ entry: FgramCatalogEntry, enabled: Bool) {
        if !enabled {
            FgramPluginEngine.shared.unloadPlugin(id: entry.id)
            FgramSettingsStore.shared.update { settings in
                settings.plugins.enabledPluginIds.removeAll(where: { $0 == entry.id })
            }
            self.statusLabel.text = "Отключён: \(entry.name)"
            return
        }
        let pSettings = FgramSettingsStore.shared.current().plugins
        self.statusLabel.text = "Установка \(entry.name)…"
        FgramCatalogClient.downloadAndInstall(
            entry: entry,
            catalogURLString: pSettings.catalogUrl,
            apiKey: pSettings.serverApiKey
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.statusLabel.text = "Установлен и активен: \(entry.name)"
                self.renderEntries()
            case let .failure(error):
                self.statusLabel.text = "Ошибка установки \(entry.name): \(error.localizedDescription)"
                self.renderEntries()
            }
        }
    }
}
