import AsyncDisplayKit
import Display
import FgramCore
import UIKit

/// Main Fgram settings tab with 3D swallow emblem, clean grouped bento columns, and search.
public final class FgramSettingsController: ViewController, UISearchBarDelegate {
    private let scrollView = UIScrollView()
    private let rootStack = UIStackView()

    private let closeButton = UIButton(type: .system)
    private let themeToggleButton = UIButton(type: .system)
    private let searchField = UISearchBar()

    private let heroContainer = UIView()
    private let swift3DView = FgramSwift3DView(frame: CGRect(x: 0, y: 0, width: 116, height: 116))

    private var sectionHeaders: [UILabel] = []
    private let bentoContainer = UIStackView()
    private let searchResultsContainer = UIStackView()
    private let footerLabel = UILabel()

    private var themeButtons: [UIButton] = []
    private var tileViews: [FgramBentoTileView] = []
    private var quickCardGhost: FgramBentoTileView?
    private var quickCardDeleted: FgramBentoTileView?
    private var quickCardEdited: FgramBentoTileView?
    private var quickCardCancelSend: FgramBentoTileView?

    let localAccount: Int64
    var videoRequest: UUID?

    public init(accountTitle: String = "", accountHandle: String = "", localAccount: Int64) {
        self.localAccount = localAccount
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

        self.setupTopHeaderAndSearch()
        self.setupHeroAndQuickLinks()

        self.searchResultsContainer.axis = .vertical
        self.searchResultsContainer.spacing = 8
        self.searchResultsContainer.isHidden = true
        self.rootStack.addArrangedSubview(self.searchResultsContainer)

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

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        self.themeToggleButton.setImage(UIImage(systemName: "circle.lefthalf.filled", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        self.themeToggleButton.layer.cornerRadius = 19
        self.themeToggleButton.layer.borderWidth = 1
        self.themeToggleButton.translatesAutoresizingMaskIntoConstraints = false
        self.themeToggleButton.widthAnchor.constraint(equalToConstant: 38).isActive = true
        self.themeToggleButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        self.themeToggleButton.addTarget(self, action: #selector(self.cycleThemeStyle), for: .touchUpInside)

        topRow.addArrangedSubview(self.closeButton)
        topRow.addArrangedSubview(spacer)
        topRow.addArrangedSubview(self.themeToggleButton)
        self.rootStack.addArrangedSubview(topRow)

        self.searchField.searchBarStyle = .minimal
        self.searchField.placeholder = "Поиск по настройкам"
        self.searchField.delegate = self
        self.searchField.layer.cornerRadius = 16
        self.searchField.layer.cornerCurve = .continuous
        self.searchField.clipsToBounds = true
        self.rootStack.addArrangedSubview(self.searchField)
    }

    private func setupHeroAndQuickLinks() {
        self.swift3DView.translatesAutoresizingMaskIntoConstraints = false
        self.heroContainer.addSubview(self.swift3DView)
        NSLayoutConstraint.activate([
            self.swift3DView.widthAnchor.constraint(equalToConstant: 118),
            self.swift3DView.heightAnchor.constraint(equalToConstant: 118),
            self.swift3DView.centerXAnchor.constraint(equalTo: self.heroContainer.centerXAnchor),
            self.swift3DView.topAnchor.constraint(equalTo: self.heroContainer.topAnchor, constant: 4),
            self.swift3DView.bottomAnchor.constraint(equalTo: self.heroContainer.bottomAnchor, constant: -4),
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

    private func addColumnGroupHeader(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        self.sectionHeaders.append(label)
        self.bentoContainer.addArrangedSubview(label)
    }

    private func addTwoColumnRow(_ left: UIView, _ right: UIView) {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.distribution = .fillEqually
        row.addArrangedSubview(left)
        row.addArrangedSubview(right)
        self.bentoContainer.addArrangedSubview(row)
    }

    private func setupBentoContent() {
        let s = FgramSettingsStore.shared.current()

        self.addColumnGroupHeader("Быстрые функции")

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
        self.addTwoColumnRow(ghostTile, deletedTile)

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

        let cancelSendTile = FgramBentoTileView(
            title: "Отмена отправки",
            subtitle: "Крестик на 1.8 с",
            symbolName: "xmark.circle",
            hasToggle: true,
            isOn: FgramExtraSettingsStore.shared.cancelSendDelayEnabled,
            onToggle: { v in FgramExtraSettingsStore.shared.cancelSendDelayEnabled = v },
            onTap: { [weak self] in self?.openSection(.messages, title: "Сообщения") }
        )
        cancelSendTile.heightAnchor.constraint(equalToConstant: 118).isActive = true
        self.quickCardEdited = editedTile
        self.quickCardCancelSend = cancelSendTile
        self.addTwoColumnRow(editedTile, cancelSendTile)
        self.tileViews.append(contentsOf: [ghostTile, deletedTile, editedTile, cancelSendTile])

        if #available(iOS 14.0, *) {
            let video = self.videoTile()
            video.heightAnchor.constraint(equalToConstant: 92).isActive = true
            self.bentoContainer.addArrangedSubview(video)
            self.tileViews.append(video)
        }
        let collectibles = self.localNFTTile()
        collectibles.heightAnchor.constraint(equalToConstant: 92).isActive = true
        self.bentoContainer.addArrangedSubview(collectibles)
        self.tileViews.append(collectibles)
        self.bentoContainer.addArrangedSubview(self.makeAppearanceCard())

        // Column Group 1: Privacy & Navigation
        self.addColumnGroupHeader("Приватность и интерфейс")
        let row1A = FgramBentoTileView(title: "Режим призрака", subtitle: "Статусы и чтение", symbolName: "eye.slash", onTap: { [weak self] in
            self?.openSection(.ghost, title: "Режим призрака")
        })
        let row1B = FgramBentoTileView(title: "Профили", subtitle: "ID, DC, скрытие", symbolName: "person.crop.rectangle", onTap: { [weak self] in
            self?.openSection(.profiles, title: "Профили")
        })
        row1A.heightAnchor.constraint(equalToConstant: 108).isActive = true
        row1B.heightAnchor.constraint(equalToConstant: 108).isActive = true
        self.addTwoColumnRow(row1A, row1B)

        let row2A = FgramBentoTileView(title: "Вкладки", subtitle: "Таббар и поиск", symbolName: "rectangle.bottomthird.inset.filled", onTap: { [weak self] in
            self?.openSection(.tabs, title: "Вкладки")
        })
        let row2B = FgramBentoTileView(title: "Папки", subtitle: "Позиция, все чаты", symbolName: "folder", onTap: { [weak self] in
            self?.openSection(.folders, title: "Папки")
        })
        row2A.heightAnchor.constraint(equalToConstant: 108).isActive = true
        row2B.heightAnchor.constraint(equalToConstant: 108).isActive = true
        self.addTwoColumnRow(row2A, row2B)
        self.tileViews.append(contentsOf: [row1A, row1B, row2A, row2B])

        // Column Group 2: Chats & Media
        self.addColumnGroupHeader("Чаты, медиа и сообщения")
        let row3A = FgramBentoTileView(title: "Сообщения", subtitle: "Удалённые, отмена", symbolName: "bubble.left.and.bubble.right", onTap: { [weak self] in
            self?.openSection(.messages, title: "Сообщения")
        })
        let row3B = FgramBentoTileView(title: "Список чатов", subtitle: "Компактность, свайпы", symbolName: "list.bullet.rectangle", onTap: { [weak self] in
            self?.openSection(.chatList, title: "Список чатов")
        })
        row3A.heightAnchor.constraint(equalToConstant: 108).isActive = true
        row3B.heightAnchor.constraint(equalToConstant: 108).isActive = true
        self.addTwoColumnRow(row3A, row3B)

        let row4A = FgramBentoTileView(title: "Камера", subtitle: "PiP, зум, без EXIF", symbolName: "camera", onTap: { [weak self] in
            self?.openSection(.camera, title: "Настройка камеры")
        })
        let row4B = FgramBentoTileView(title: "Голосовые", subtitle: "Apple Speech, мик", symbolName: "waveform", onTap: { [weak self] in
            self?.openSection(.voice, title: "Голосовые")
        })
        row4A.heightAnchor.constraint(equalToConstant: 108).isActive = true
        row4B.heightAnchor.constraint(equalToConstant: 108).isActive = true
        self.addTwoColumnRow(row4A, row4B)

        let row5A = FgramBentoTileView(title: "Сторисы", subtitle: "Шторка и репосты", symbolName: "circle.dashed", onTap: { [weak self] in
            self?.openSection(.stories, title: "Сторисы")
        })
        let row5B = FgramBentoTileView(title: "Внешний вид", subtitle: "Обводка, прозрачность", symbolName: "circle.lefthalf.filled", onTap: { [weak self] in
            self?.openSection(.appearance, title: "Внешний вид")
        })
        row5A.heightAnchor.constraint(equalToConstant: 108).isActive = true
        row5B.heightAnchor.constraint(equalToConstant: 108).isActive = true
        self.addTwoColumnRow(row5A, row5B)
        self.tileViews.append(contentsOf: [row3A, row3B, row4A, row4B, row5A, row5B])

        // Column Group 3: Extensions, Drafts & Tools
        self.addColumnGroupHeader("Расширения и инструменты")
        let pluginsTile = FgramBentoTileView(title: "Плагины", subtitle: "JavaScriptCore каталог", symbolName: "terminal", onTap: { [weak self] in
            self?.push(FgramPluginsController())
        })
        let draftsTile = FgramBentoTileView(title: "Черновики", subtitle: "История по чатам", symbolName: "clock.arrow.circlepath", onTap: { [weak self] in
            self?.push(FgramDraftsController())
        })
        pluginsTile.heightAnchor.constraint(equalToConstant: 104).isActive = true
        draftsTile.heightAnchor.constraint(equalToConstant: 104).isActive = true
        self.addTwoColumnRow(pluginsTile, draftsTile)

        let exportTile = FgramBentoTileView(title: "Экспорт конфига", subtitle: "Поделиться JSON", symbolName: "square.and.arrow.up", onTap: { [weak self] in
            self?.exportConfig()
        })
        let resetTile = FgramBentoTileView(title: "Сброс настроек", subtitle: "Вернуть стандарт", symbolName: "arrow.counterclockwise", onTap: { [weak self] in
            self?.confirmReset()
        })
        exportTile.heightAnchor.constraint(equalToConstant: 100).isActive = true
        resetTile.heightAnchor.constraint(equalToConstant: 100).isActive = true
        self.addTwoColumnRow(exportTile, resetTile)
        self.tileViews.append(contentsOf: [pluginsTile, draftsTile, exportTile, resetTile])

        self.footerLabel.text = "13.5"
        self.footerLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        self.footerLabel.textAlignment = .center
        self.bentoContainer.addArrangedSubview(self.footerLabel)
    }

    @available(iOS 14.0, *)
    private func videoTile() -> FgramBentoTileView {
        return FgramBentoTileView(title: "Видеофон профиля", subtitle: "Только на этом устройстве", symbolName: "video.fill", onTap: { [weak self] in
            self?.searchField.resignFirstResponder()
            self?.showVideoOptions()
        })
    }

    private func localNFTTile() -> FgramBentoTileView {
        return FgramBentoTileView(title: "Локальные NFT", subtitle: "Коллекция и фон профиля", symbolName: "gift.fill", onTap: { [weak self] in
            guard let self else { return }
            self.searchField.resignFirstResponder()
            self.present(UINavigationController(rootViewController: FgramNFTGallery(account: self.localAccount)), animated: true)
        })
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

        let labels = ["Серый", "Светлая", "AMOLED"]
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
        let alert = UIAlertController(title: "Сбросить настройки?", message: "Все параметры вернутся к исходным значениям.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сбросить", style: .destructive) { [weak self] _ in
            FgramSettingsStore.shared.update { $0 = FgramSettings() }
            FgramExtraSettingsStore.shared.cancelSendDelayEnabled = true
            self?.quickCardGhost?.setToggleState(false)
            self?.quickCardDeleted?.setToggleState(false)
            self?.quickCardEdited?.setToggleState(false)
            self?.quickCardCancelSend?.setToggleState(true)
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

        self.searchField.backgroundColor = p.cardSurface
        self.searchField.searchTextField.textColor = p.primaryText
        self.searchField.searchTextField.tintColor = p.accent

        for header in self.sectionHeaders {
            header.textColor = p.primaryText
        }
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
        if #available(iOS 14.0, *), ["Видеофон профиля", "Видео", "Фон профиля"].contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
            let tile = self.videoTile()
            tile.heightAnchor.constraint(equalToConstant: 78).isActive = true
            tile.applyPalette(p)
            self.searchResultsContainer.addArrangedSubview(tile)
        }
        if ["Локальные NFT", "НФТ", "Подарки", "Фон профиля"].contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
            let tile = self.localNFTTile()
            tile.heightAnchor.constraint(equalToConstant: 78).isActive = true
            tile.applyPalette(p)
            self.searchResultsContainer.addArrangedSubview(tile)
        }
        for item in matches {
            let tile = FgramBentoTileView(
                title: item.title,
                subtitle: "Раздел: \(self.sectionDisplayName(item.section))",
                symbolName: "magnifyingglass",
                onTap: { [weak self] in
                    self?.openSection(item.section, title: self?.sectionDisplayName(item.section) ?? "Настройки")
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
