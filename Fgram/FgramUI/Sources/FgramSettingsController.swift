import AsyncDisplayKit
import Display
import FgramCore
import UIKit

/// Main Fgram settings tab screen in monochrome Bento layout (modeled on user's reference screenshots).
public final class FgramSettingsController: ViewController, UISearchBarDelegate {
    private let accountTitle: String
    private let accountHandle: String

    private let scrollView = UIScrollView()
    private let rootStack = UIStackView()

    private let closeButton = UIButton(type: .system)
    private let accountPill = UIView()
    private let accountPillLabel = UILabel()
    private let themeToggleButton = UIButton(type: .system)
    private let searchField = UISearchBar()

    private let heroContainer = UIView()
    private let heroMark = UILabel()
    private let heroTitle = UILabel()
    private let heroSubtitle = UILabel()

    private let sectionsHeaderLabel = UILabel()
    private let otherHeaderLabel = UILabel()
    private let bentoContainer = UIStackView()
    private let searchResultsContainer = UIStackView()
    private let footerLabel = UILabel()

    private var themeButtons: [UIButton] = []
    private var tileViews: [FgramBentoTileView] = []
    private var quickCardGhost: FgramBentoTileView?
    private var quickCardDeleted: FgramBentoTileView?
    private var quickCardEdited: FgramBentoTileView?
    private var quickCardExif: FgramBentoTileView?

    public init(accountTitle: String = "Fgram", accountHandle: String = "@fgram") {
        self.accountTitle = accountTitle
        self.accountHandle = accountHandle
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
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let topInset = max(layout.safeInsets.top, layout.statusBarHeight ?? 20.0)
        self.scrollView.frame = CGRect(origin: .zero, size: layout.size)
        self.scrollView.contentInset = UIEdgeInsets(top: topInset + 6.0, left: 0, bottom: max(layout.safeInsets.bottom, 28.0), right: 0)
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
        self.scrollView.keyboardDismissMode = .onDrag
        self.displayNode.view.addSubview(self.scrollView)

        self.rootStack.axis = .vertical
        self.rootStack.spacing = 12
        self.rootStack.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView.addSubview(self.rootStack)

        NSLayoutConstraint.activate([
            self.rootStack.topAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.topAnchor, constant: 4),
            self.rootStack.leadingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            self.rootStack.trailingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            self.rootStack.bottomAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
        ])

        // 1. Search bar at the very top + compact nav pill row (per user spec)
        self.setupTopHeaderAndSearch()

        // 2. Centered Fgram mark & 3-tile quick links (Channel, Chat, Source)
        self.setupHeroAndQuickLinks()

        // 3. Search results container (visible only while searching)
        self.searchResultsContainer.axis = .vertical
        self.searchResultsContainer.spacing = 8
        self.searchResultsContainer.isHidden = true
        self.rootStack.addArrangedSubview(self.searchResultsContainer)

        // 4. Bento grid (Quick toggles, Monochrome preset, Разделы, Другое)
        self.bentoContainer.axis = .vertical
        self.bentoContainer.spacing = 12
        self.rootStack.addArrangedSubview(self.bentoContainer)
        self.setupBentoContent()
    }

    private func setupTopHeaderAndSearch() {
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.spacing = 10

        self.closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        self.closeButton.layer.cornerRadius = 19
        self.closeButton.layer.borderWidth = 1
        self.closeButton.translatesAutoresizingMaskIntoConstraints = false
        self.closeButton.widthAnchor.constraint(equalToConstant: 38).isActive = true
        self.closeButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        self.closeButton.addTarget(self, action: #selector(self.handleClose), for: .touchUpInside)

        self.accountPill.layer.cornerRadius = 19
        self.accountPill.layer.borderWidth = 1
        self.accountPillLabel.text = "\(self.accountTitle) · \(self.accountHandle)"
        self.accountPillLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        self.accountPillLabel.textAlignment = .center
        self.accountPillLabel.translatesAutoresizingMaskIntoConstraints = false
        self.accountPill.addSubview(self.accountPillLabel)
        NSLayoutConstraint.activate([
            self.accountPill.heightAnchor.constraint(equalToConstant: 38),
            self.accountPillLabel.leadingAnchor.constraint(equalTo: self.accountPill.leadingAnchor, constant: 14),
            self.accountPillLabel.trailingAnchor.constraint(equalTo: self.accountPill.trailingAnchor, constant: -14),
            self.accountPillLabel.centerYAnchor.constraint(equalTo: self.accountPill.centerYAnchor),
        ])

        self.themeToggleButton.setImage(UIImage(systemName: "circle.lefthalf.filled", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        self.themeToggleButton.layer.cornerRadius = 19
        self.themeToggleButton.layer.borderWidth = 1
        self.themeToggleButton.translatesAutoresizingMaskIntoConstraints = false
        self.themeToggleButton.widthAnchor.constraint(equalToConstant: 38).isActive = true
        self.themeToggleButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        self.themeToggleButton.addTarget(self, action: #selector(self.cycleThemeStyle), for: .touchUpInside)

        topRow.addArrangedSubview(self.closeButton)
        topRow.addArrangedSubview(self.accountPill)
        topRow.addArrangedSubview(self.themeToggleButton)
        self.rootStack.addArrangedSubview(topRow)

        self.searchField.searchBarStyle = .minimal
        self.searchField.placeholder = "Поиск по настройкам Fgram"
        self.searchField.delegate = self
        self.searchField.layer.cornerRadius = 16
        self.searchField.layer.cornerCurve = .continuous
        self.searchField.clipsToBounds = true
        self.rootStack.addArrangedSubview(self.searchField)
    }

    private func setupHeroAndQuickLinks() {
        self.heroMark.text = "F"
        self.heroMark.textAlignment = .center
        self.heroMark.font = UIFont.systemFont(ofSize: 28, weight: .black)
        self.heroMark.layer.cornerRadius = 18
        self.heroMark.layer.cornerCurve = .continuous
        self.heroMark.clipsToBounds = true

        self.heroTitle.text = "Fgram"
        self.heroTitle.font = UIFont.systemFont(ofSize: 30, weight: .bold)
        self.heroTitle.textAlignment = .center

        self.heroSubtitle.text = "13.5 · Monochrome Minimalist"
        self.heroSubtitle.font = UIFont.systemFont(ofSize: 13.5, weight: .medium)
        self.heroSubtitle.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [self.heroMark, self.heroTitle, self.heroSubtitle])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.heroContainer.addSubview(stack)
        NSLayoutConstraint.activate([
            self.heroMark.widthAnchor.constraint(equalToConstant: 56),
            self.heroMark.heightAnchor.constraint(equalToConstant: 56),
            stack.topAnchor.constraint(equalTo: self.heroContainer.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: self.heroContainer.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: self.heroContainer.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: self.heroContainer.trailingAnchor),
        ])
        self.rootStack.addArrangedSubview(self.heroContainer)

        let linksRow = UIStackView()
        linksRow.axis = .horizontal
        linksRow.distribution = .fillEqually
        linksRow.spacing = 10
        let pluginsQuick = self.makeMiniTile(title: "Плагины", symbol: "puzzlepiece.extension") { [weak self] in
            self?.push(FgramPluginsController())
        }
        let appearanceQuick = self.makeMiniTile(title: "Стиль", symbol: "circle.lefthalf.filled") { [weak self] in
            self?.openSection(.appearance, title: "Внешний вид")
        }
        let ghostQuick = self.makeMiniTile(title: "Призрак", symbol: "eye.slash") { [weak self] in
            self?.openSection(.ghost, title: "Режим призрака")
        }
        linksRow.addArrangedSubview(pluginsQuick)
        linksRow.addArrangedSubview(appearanceQuick)
        linksRow.addArrangedSubview(ghostQuick)
        self.rootStack.addArrangedSubview(linksRow)
    }

    private func makeMiniTile(title: String, symbol: String, action: @escaping () -> Void) -> FgramBentoTileView {
        let tile = FgramBentoTileView(
            title: title,
            subtitle: "",
            symbolName: symbol,
            hasToggle: false,
            onTap: action
        )
        tile.heightAnchor.constraint(equalToConstant: 82).isActive = true
        self.tileViews.append(tile)
        return tile
    }

    private func setupBentoContent() {
        let s = FgramSettingsStore.shared.current()

        // 2x2 quick toggle grid (matching screenshot #3)
        let quickRow1 = UIStackView()
        quickRow1.axis = .horizontal
        quickRow1.distribution = .fillEqually
        quickRow1.spacing = 10

        let ghostTile = FgramBentoTileView(
            title: "Призрак",
            subtitle: "Скрыть онлайн",
            symbolName: "eye.slash",
            hasToggle: true,
            isOn: s.ghost.hideOnlineStatus,
            onToggle: { v in FgramSettingsStore.shared.update { $0.ghost.hideOnlineStatus = v } },
            onTap: { [weak self] in self?.openSection(.ghost, title: "Режим призрака") }
        )
        ghostTile.heightAnchor.constraint(equalToConstant: 118).isActive = true

        let deletedTile = FgramBentoTileView(
            title: "Удалённые",
            subtitle: "Сохранять в чате",
            symbolName: "trash.slash",
            hasToggle: true,
            isOn: s.messages.showDeletedMessages,
            onToggle: { v in FgramSettingsStore.shared.update { $0.messages.showDeletedMessages = v } },
            onTap: { [weak self] in self?.openSection(.messages, title: "Сообщения") }
        )
        deletedTile.heightAnchor.constraint(equalToConstant: 118).isActive = true
        self.quickCardGhost = ghostTile
        self.quickCardDeleted = deletedTile
        quickRow1.addArrangedSubview(ghostTile)
        quickRow1.addArrangedSubview(deletedTile)
        self.bentoContainer.addArrangedSubview(quickRow1)

        let quickRow2 = UIStackView()
        quickRow2.axis = .horizontal
        quickRow2.distribution = .fillEqually
        quickRow2.spacing = 10

        let editedTile = FgramBentoTileView(
            title: "История правок",
            subtitle: "Оригинал текста",
            symbolName: "pencil.and.outline",
            hasToggle: true,
            isOn: s.messages.showOriginalTextInEdited,
            onToggle: { v in FgramSettingsStore.shared.update { $0.messages.showOriginalTextInEdited = v } },
            onTap: { [weak self] in self?.openSection(.messages, title: "Сообщения") }
        )
        editedTile.heightAnchor.constraint(equalToConstant: 118).isActive = true

        let exifTile = FgramBentoTileView(
            title: "Без EXIF",
            subtitle: "Чистые медиа",
            symbolName: "camera.metering.none",
            hasToggle: true,
            isOn: s.camera.stripMetadata,
            onToggle: { v in FgramSettingsStore.shared.update { $0.camera.stripMetadata = v } },
            onTap: { [weak self] in self?.openSection(.camera, title: "Настройка камеры") }
        )
        exifTile.heightAnchor.constraint(equalToConstant: 118).isActive = true
        self.quickCardEdited = editedTile
        self.quickCardExif = exifTile
        quickRow2.addArrangedSubview(editedTile)
        quickRow2.addArrangedSubview(exifTile)
        self.bentoContainer.addArrangedSubview(quickRow2)
        self.tileViews.append(contentsOf: [ghostTile, deletedTile, editedTile, exifTile])

        // Monochrome palette switcher card (matching "Оформление" card in screenshot #3)
        self.bentoContainer.addArrangedSubview(self.makeAppearanceCard())

        // "Разделы" asymmetric bento block (matching screenshot #2)
        self.sectionsHeaderLabel.text = "Разделы"
        self.sectionsHeaderLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        self.bentoContainer.addArrangedSubview(self.sectionsHeaderLabel)

        let topBento = UIStackView()
        topBento.axis = .horizontal
        topBento.spacing = 10
        topBento.distribution = .fillEqually

        let leftTall = FgramBentoTileView(
            title: "Внешний вид",
            subtitle: "Ч/Б темы, обводка, прозрачность",
            symbolName: "circle.lefthalf.filled",
            onTap: { [weak self] in self?.openSection(.appearance, title: "Внешний вид") }
        )
        leftTall.heightAnchor.constraint(equalToConstant: 196).isActive = true

        let rightStack = UIStackView()
        rightStack.axis = .vertical
        rightStack.spacing = 10
        rightStack.distribution = .fillEqually

        let messagesCard = FgramBentoTileView(
            title: "Сообщения",
            subtitle: "Удалённые, скорость, стикеры",
            symbolName: "bubble.left.and.bubble.right",
            onTap: { [weak self] in self?.openSection(.messages, title: "Сообщения") }
        )
        let profilesCard = FgramBentoTileView(
            title: "Профили",
            subtitle: "ID, DC, скрытие номера",
            symbolName: "person.crop.rectangle",
            onTap: { [weak self] in self?.openSection(.profiles, title: "Профили") }
        )
        rightStack.addArrangedSubview(messagesCard)
        rightStack.addArrangedSubview(profilesCard)

        topBento.addArrangedSubview(leftTall)
        topBento.addArrangedSubview(rightStack)
        self.bentoContainer.addArrangedSubview(topBento)
        self.tileViews.append(contentsOf: [leftTall, messagesCard, profilesCard])

        // Full-width featured card: Plugins
        let pluginsWide = FgramBentoTileView(
            title: "Плагины",
            subtitle: "JavaScriptCore движок и JSON-каталог",
            symbolName: "terminal",
            onTap: { [weak self] in self?.push(FgramPluginsController()) }
        )
        pluginsWide.heightAnchor.constraint(equalToConstant: 96).isActive = true
        self.bentoContainer.addArrangedSubview(pluginsWide)
        self.tileViews.append(pluginsWide)

        // Remaining 2-column section pairs
        let pairs: [(FgramSectionId, String, String, String, FgramSectionId, String, String, String)] = [
            (.tabs, "Вкладки", "Таббар, поиск, высота", "rectangle.bottomthird.inset.filled", .folders, "Папки", "Позиция, все чаты", "folder"),
            (.chatList, "Список чатов", "Компактность, свайпы", "list.bullet.rectangle", .stories, "Сторисы", "Шторка и репосты", "circle.dashed"),
            (.camera, "Камера", "PiP, задняя, без EXIF", "camera", .voice, "Голосовые", "Apple Speech, микрофон", "waveform"),
        ]
        for pair in pairs {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 10
            row.distribution = .fillEqually

            let a = FgramBentoTileView(title: pair.1, subtitle: pair.2, symbolName: pair.3, onTap: { [weak self] in
                self?.openSection(pair.0, title: pair.1)
            })
            let b = FgramBentoTileView(title: pair.5, subtitle: pair.6, symbolName: pair.7, onTap: { [weak self] in
                self?.openSection(pair.4, title: pair.5)
            })
            a.heightAnchor.constraint(equalToConstant: 112).isActive = true
            b.heightAnchor.constraint(equalToConstant: 112).isActive = true
            row.addArrangedSubview(a)
            row.addArrangedSubview(b)
            self.bentoContainer.addArrangedSubview(row)
            self.tileViews.append(contentsOf: [a, b])
        }

        // "Другое" section (matching screenshot #1)
        self.otherHeaderLabel.text = "Другое"
        self.otherHeaderLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        self.bentoContainer.addArrangedSubview(self.otherHeaderLabel)

        let otherRow = UIStackView()
        otherRow.axis = .horizontal
        otherRow.spacing = 10
        otherRow.distribution = .fillEqually

        let exportTile = FgramBentoTileView(
            title: "Экспорт конфига",
            subtitle: "Поделиться JSON",
            symbolName: "square.and.arrow.up",
            onTap: { [weak self] in self?.exportConfig() }
        )
        exportTile.heightAnchor.constraint(equalToConstant: 102).isActive = true

        let resetTile = FgramBentoTileView(
            title: "Сброс настроек",
            subtitle: "Вернуть стандарт",
            symbolName: "arrow.counterclockwise",
            onTap: { [weak self] in self?.confirmReset() }
        )
        resetTile.heightAnchor.constraint(equalToConstant: 102).isActive = true
        otherRow.addArrangedSubview(exportTile)
        otherRow.addArrangedSubview(resetTile)
        self.bentoContainer.addArrangedSubview(otherRow)
        self.tileViews.append(contentsOf: [exportTile, resetTile])

        self.footerLabel.text = "Fgram 13.5 · Monochrome Build"
        self.footerLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        self.footerLabel.textAlignment = .center
        self.bentoContainer.addArrangedSubview(self.footerLabel)
    }

    private func makeAppearanceCard() -> UIView {
        let card = UIView()
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1.0
        card.tag = 501

        let title = UILabel()
        title.text = "Оформление"
        title.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        title.tag = 502

        let segRow = UIStackView()
        segRow.axis = .horizontal
        segRow.spacing = 8
        segRow.distribution = .fillEqually

        let labels = ["Система", "Светлая", "AMOLED"]
        for (idx, label) in labels.enumerated() {
            let btn = UIButton(type: .system)
            btn.setTitle(label, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
            btn.layer.cornerRadius = 12
            btn.heightAnchor.constraint(equalToConstant: 36).isActive = true
            btn.tag = idx
            btn.addTarget(self, action: #selector(self.selectThemeButton(_:)), for: .touchUpInside)
            segRow.addArrangedSubview(btn)
            self.themeButtons.append(btn)
        }

        let vStack = UIStackView(arrangedSubviews: [title, segRow])
        vStack.axis = .vertical
        vStack.spacing = 12
        vStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(vStack)
        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 15),
            vStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -15),
            vStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 15),
            vStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -15),
        ])
        return card
    }

    @objc private func selectThemeButton(_ sender: UIButton) {
        let style = FgramThemeStyle.allCases[sender.tag]
        FgramSettingsStore.shared.update { $0.themeStyle = style }
        self.applyPalette()
    }

    @objc private func cycleThemeStyle() {
        let all = FgramThemeStyle.allCases
        let current = FgramSettingsStore.shared.current().themeStyle
        let nextIndex = ((all.firstIndex(of: current) ?? 0) + 1) % all.count
        FgramSettingsStore.shared.update { $0.themeStyle = all[nextIndex] }
        self.applyPalette()
    }

    @objc private func handleClose() {
        self.dismiss(completion: nil)
    }

    private func openSection(_ section: FgramSectionId, title: String) {
        if section == .plugins {
            self.push(FgramPluginsController())
            return
        }
        self.push(FgramSectionController(sectionId: section, title: title))
    }

    private func exportConfig() {
        guard let data = try? FgramSettingsStore.shared.exportJSON(),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = self.view
        self.present(activity, animated: true)
    }

    private func confirmReset() {
        let alert = UIAlertController(title: "Сбросить настройки Fgram?", message: "Все параметры вернутся к исходным значениям.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сбросить", style: .destructive) { [weak self] _ in
            FgramSettingsStore.shared.update { $0 = FgramSettings() }
            self?.quickCardGhost?.setToggleState(false)
            self?.quickCardDeleted?.setToggleState(false)
            self?.quickCardEdited?.setToggleState(false)
            self?.quickCardExif?.setToggleState(true)
            self?.applyPalette()
        })
        self.present(alert, animated: true)
    }

    private func applyPalette() {
        let p = self.palette()
        let selectedIdx = FgramThemeStyle.allCases.firstIndex(of: FgramSettingsStore.shared.current().themeStyle) ?? 0

        self.displayNode.backgroundColor = p.background
        self.scrollView.backgroundColor = p.background

        for btn in [self.closeButton, self.themeToggleButton] {
            btn.backgroundColor = p.cardSurface
            btn.tintColor = p.primaryText
            btn.layer.borderColor = p.hairlineBorder.cgColor
        }
        self.accountPill.backgroundColor = p.cardSurface
        self.accountPill.layer.borderColor = p.hairlineBorder.cgColor
        self.accountPillLabel.textColor = p.primaryText

        self.searchField.backgroundColor = p.cardSurface
        self.searchField.searchTextField.textColor = p.primaryText
        self.searchField.searchTextField.tintColor = p.accent

        self.heroMark.backgroundColor = p.accent
        self.heroMark.textColor = p.accentForeground
        self.heroTitle.textColor = p.primaryText
        self.heroSubtitle.textColor = p.secondaryText

        self.sectionsHeaderLabel.textColor = p.primaryText
        self.otherHeaderLabel.textColor = p.primaryText
        self.footerLabel.textColor = p.secondaryText

        if let card = self.bentoContainer.viewWithTag(501) {
            card.backgroundColor = p.cardSurface
            card.layer.borderColor = p.hairlineBorder.cgColor
            if let title = card.viewWithTag(502) as? UILabel {
                title.textColor = p.primaryText
            }
        }
        for (idx, btn) in self.themeButtons.enumerated() {
            let active = idx == selectedIdx
            btn.backgroundColor = active ? p.accent : p.cardHighlightSurface
            btn.setTitleColor(active ? p.accentForeground : p.primaryText, for: .normal)
        }
        for tile in self.tileViews {
            tile.applyPalette(p)
        }

        self.setStatusBarStyle(p.isDark ? .White : .Black, animated: false)
    }

    // MARK: - Search

    public func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !query.isEmpty
        self.heroContainer.isHidden = isSearching
        self.bentoContainer.isHidden = isSearching
        self.searchResultsContainer.isHidden = !isSearching

        for sub in self.searchResultsContainer.arrangedSubviews {
            self.searchResultsContainer.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        guard isSearching else { return }

        let matches = FgramSearchIndex.search(query)
        let p = self.palette()
        for item in matches {
            let tile = FgramBentoTileView(
                title: item.title,
                subtitle: "Раздел: \(self.sectionDisplayName(item.section))",
                symbolName: "magnifyingglass",
                onTap: { [weak self] in
                    self?.openSection(item.section, title: self?.sectionDisplayName(item.section) ?? "Fgram")
                }
            )
            tile.heightAnchor.constraint(equalToConstant: 78).isActive = true
            tile.applyPalette(p)
            self.searchResultsContainer.addArrangedSubview(tile)
        }
    }

    private func sectionDisplayName(_ section: FgramSectionId) -> String {
        switch section {
        case .appearance: return "Внешний вид"
        case .ghost: return "Режим призрака"
        case .profiles: return "Профили"
        case .tabs: return "Вкладки"
        case .folders: return "Папки"
        case .chatList: return "Список чатов"
        case .stories: return "Сторисы"
        case .camera: return "Настройка камеры"
        case .messages: return "Сообщения"
        case .voice: return "Голосовые"
        case .plugins: return "Плагины"
        }
    }
}
