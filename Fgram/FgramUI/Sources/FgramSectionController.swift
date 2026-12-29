import AsyncDisplayKit
import Display
import FgramCore
import FgramPluginEngine
import UIKit

/// Detail settings controller for any Fgram section with categorized column cards and non-overflowing switches.
public final class FgramSectionController: ViewController {
    private let sectionId: FgramSectionId
    private let sectionTitle: String

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let backButton = UIButton(type: .system)
    private let headerLabel = UILabel()

    public init(sectionId: FgramSectionId, title: String) {
        self.sectionId = sectionId
        self.sectionTitle = title
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .default
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func displayNodeDidLoad() {
        super.displayNodeDidLoad()
        self.setupHierarchy()
        self.rebuildRows()
        self.applyPalette()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let topInset = max(layout.safeInsets.top, layout.statusBarHeight ?? 20.0)
        self.scrollView.frame = CGRect(origin: .zero, size: layout.size)
        self.scrollView.contentInset = UIEdgeInsets(top: topInset + 8.0, left: 0, bottom: max(layout.safeInsets.bottom, 24.0), right: 0)
        self.scrollView.scrollIndicatorInsets = self.scrollView.contentInset
    }

    private func setupHierarchy() {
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

        let backConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: backConfig), for: .normal)
        self.backButton.layer.cornerRadius = 18
        self.backButton.layer.borderWidth = 1.0
        self.backButton.translatesAutoresizingMaskIntoConstraints = false
        self.backButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.heightAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.addTarget(self, action: #selector(self.handleBack), for: .touchUpInside)

        self.headerLabel.text = self.sectionTitle
        self.headerLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)

        headerRow.addArrangedSubview(self.backButton)
        headerRow.addArrangedSubview(self.headerLabel)
        self.contentStack.addArrangedSubview(headerRow)
    }

    @objc private func handleBack() {
        self.dismiss(completion: nil)
    }

    private func palette() -> FgramMonochromePalette {
        let style = FgramSettingsStore.shared.current().themeStyle
        return FgramMonochromePalette.resolve(style: style, interfaceStyle: self.traitCollection.userInterfaceStyle)
    }

    private func applyPalette() {
        let p = self.palette()
        self.displayNode.backgroundColor = p.background
        self.scrollView.backgroundColor = p.background
        self.headerLabel.textColor = p.primaryText
        self.backButton.backgroundColor = p.cardSurface
        self.backButton.tintColor = p.primaryText
        self.backButton.layer.borderColor = p.hairlineBorder.cgColor
        self.setStatusBarStyle(p.isDark ? .White : .Black, animated: false)
    }

    private func makeCardGroup(title: String) -> UIStackView {
        let p = self.palette()
        let titleLabel = UILabel()
        titleLabel.text = title.uppercased()
        titleLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = p.secondaryText

        let titleContainer = UIView()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleContainer.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: titleContainer.topAnchor, constant: 6),
            titleLabel.bottomAnchor.constraint(equalTo: titleContainer.bottomAnchor, constant: -2),
            titleLabel.leadingAnchor.constraint(equalTo: titleContainer.leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: titleContainer.trailingAnchor, constant: -6),
        ])
        self.contentStack.addArrangedSubview(titleContainer)

        let wrapper = UIStackView()
        wrapper.axis = .vertical
        wrapper.spacing = 0
        wrapper.backgroundColor = p.cardSurface
        wrapper.layer.cornerRadius = 20
        wrapper.layer.cornerCurve = .continuous
        wrapper.layer.borderWidth = 1.0
        wrapper.layer.borderColor = p.hairlineBorder.cgColor
        wrapper.clipsToBounds = true
        self.contentStack.addArrangedSubview(wrapper)
        return wrapper
    }

    private func appendSeparatorIfNeeded(to card: UIStackView) {
        guard !card.arrangedSubviews.isEmpty else { return }
        let p = self.palette()
        let sep = UIView()
        sep.backgroundColor = p.hairlineBorder
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.heightAnchor.constraint(equalToConstant: 1.0 / max(1.0, self.traitCollection.displayScale)).isActive = true
        card.addArrangedSubview(sep)
    }

    private func addToggleRow(to card: UIStackView, title: String, subtitle: String? = nil, value: Bool, onChange: @escaping (Bool) -> Void) {
        let p = self.palette()
        let row = UIView()

        let label = UILabel()
        label.text = title
        label.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        label.textColor = p.primaryText
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let toggle = FgramSwitchControl(isOn: value)
        toggle.applyPalette(p)
        toggle.onToggle = onChange

        let textStack = UIStackView(arrangedSubviews: [label])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let subtitle {
            let sub = UILabel()
            sub.text = subtitle
            sub.font = UIFont.systemFont(ofSize: 12.5, weight: .regular)
            sub.textColor = p.secondaryText
            sub.numberOfLines = 0
            sub.lineBreakMode = .byWordWrapping
            sub.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textStack.addArrangedSubview(sub)
        }

        textStack.translatesAutoresizingMaskIntoConstraints = false
        toggle.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(textStack)
        row.addSubview(toggle)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            textStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -12),
            textStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            textStack.trailingAnchor.constraint(equalTo: toggle.leadingAnchor, constant: -12),
            toggle.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
        ])

        self.appendSeparatorIfNeeded(to: card)
        card.addArrangedSubview(row)
    }

    private func addActionRow(to card: UIStackView, title: String, subtitle: String? = nil, action: @escaping () -> Void) {
        let p = self.palette()
        let button = FgramRowButton(onTap: action)

        let label = UILabel()
        label.text = title
        label.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        label.textColor = p.primaryText
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false

        let textStack = UIStackView(arrangedSubviews: [label])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.isUserInteractionEnabled = false
        if let subtitle {
            let sub = UILabel()
            sub.text = subtitle
            sub.font = UIFont.systemFont(ofSize: 12.5, weight: .regular)
            sub.textColor = p.secondaryText
            sub.numberOfLines = 0
            textStack.addArrangedSubview(sub)
        }

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = p.secondaryText
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        textStack.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(textStack)
        button.addSubview(chevron)

        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            textStack.topAnchor.constraint(equalTo: button.topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -12),
            textStack.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 16),
            textStack.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -12),
            chevron.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -16),
        ])

        self.appendSeparatorIfNeeded(to: card)
        card.addArrangedSubview(button)
    }

    private func addSliderRow(to card: UIStackView, title: String, value: Float, min: Float, max: Float, format: @escaping (Float) -> String, onChange: @escaping (Float) -> Void) {
        let p = self.palette()
        let row = UIView()
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        titleLabel.textColor = p.primaryText
        titleLabel.numberOfLines = 0
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let valueLabel = UILabel()
        valueLabel.text = format(value)
        valueLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        valueLabel.textColor = p.secondaryText
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let slider = FgramClosureSlider(min: min, max: max, value: value) { updated in
            valueLabel.text = format(updated)
            onChange(updated)
        }
        slider.minimumTrackTintColor = p.accent
        slider.maximumTrackTintColor = p.cardHighlightSurface
        slider.thumbTintColor = p.accent

        let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        topRow.axis = .horizontal
        topRow.spacing = 8
        topRow.alignment = .center

        let vStack = UIStackView(arrangedSubviews: [topRow, slider])
        vStack.axis = .vertical
        vStack.spacing = 6
        vStack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(vStack)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            vStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -12),
            vStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            vStack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
        ])

        self.appendSeparatorIfNeeded(to: card)
        card.addArrangedSubview(row)
    }

    private func rebuildRows() {
        while self.contentStack.arrangedSubviews.count > 1 {
            let view = self.contentStack.arrangedSubviews[1]
            self.contentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let s = FgramSettingsStore.shared.current()

        switch self.sectionId {
        case .appearance:
            let p = self.palette()
            let themeCard = self.makeCardGroup(title: "Палитра и кнопки")
            let seg = FgramClosureSegment(
                items: ["Серый #969696", "Светлая", "AMOLED"],
                selectedIndex: FgramThemeStyle.allCases.firstIndex(of: s.themeStyle) ?? 0
            ) { [weak self] idx in
                let chosen = FgramThemeStyle.allCases[idx]
                FgramSettingsStore.shared.update { $0.themeStyle = chosen }
                self?.applyPalette()
                self?.rebuildRows()
            }
            seg.selectedSegmentTintColor = p.accent
            seg.setTitleTextAttributes([.foregroundColor: p.accentForeground], for: .selected)
            seg.setTitleTextAttributes([.foregroundColor: p.primaryText], for: .normal)
            let box = UIView()
            seg.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(seg)
            NSLayoutConstraint.activate([
                seg.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
                seg.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
                seg.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
                seg.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            ])
            themeCard.addArrangedSubview(box)

            let bubblesCard = self.makeCardGroup(title: "Пузыри сообщений")
            self.addToggleRow(to: bubblesCard, title: "Светлая обводка на сообщениях", value: s.messages.lightMessageBorder) { v in
                FgramSettingsStore.shared.update { $0.messages.lightMessageBorder = v }
            }
            self.addToggleRow(to: bubblesCard, title: "Полупрозрачные сообщения", value: s.messages.semiTransparentMessages) { v in
                FgramSettingsStore.shared.update { $0.messages.semiTransparentMessages = v }
            }
            self.addToggleRow(to: bubblesCard, title: "Прозрачные сообщения", value: s.messages.transparentMessages) { v in
                FgramSettingsStore.shared.update { $0.messages.transparentMessages = v }
            }

        case .ghost:
            let onlineCard = self.makeCardGroup(title: "Онлайн и видимость")
            self.addToggleRow(to: onlineCard, title: "Скрыть свой онлайн", value: s.ghost.hideOnlineStatus) { v in FgramSettingsStore.shared.update { $0.ghost.hideOnlineStatus = v } }
            self.addToggleRow(to: onlineCard, title: "Всегда показывать статус онлайн", value: s.ghost.alwaysOnline) { v in FgramSettingsStore.shared.update { $0.ghost.alwaysOnline = v } }

            let typingCard = self.makeCardGroup(title: "Набор текста и медиа")
            self.addToggleRow(to: typingCard, title: "Скрыть статус набора текста", value: s.ghost.hideTyping) { v in FgramSettingsStore.shared.update { $0.ghost.hideTyping = v } }
            self.addToggleRow(to: typingCard, title: "Скрыть статус записи видео", value: s.ghost.hideRecordingVideo) { v in FgramSettingsStore.shared.update { $0.ghost.hideRecordingVideo = v } }
            self.addToggleRow(to: typingCard, title: "Скрыть статус загрузки видео", value: s.ghost.hideUploadingVideo) { v in FgramSettingsStore.shared.update { $0.ghost.hideUploadingVideo = v } }
            self.addToggleRow(to: typingCard, title: "Скрыть статус записи голосового сообщения", value: s.ghost.hideRecordingVoice) { v in FgramSettingsStore.shared.update { $0.ghost.hideRecordingVoice = v } }
            self.addToggleRow(to: typingCard, title: "Скрыть статус загрузки фото", value: s.ghost.hideUploadingPhoto) { v in FgramSettingsStore.shared.update { $0.ghost.hideUploadingPhoto = v } }
            self.addToggleRow(to: typingCard, title: "Скрыть статус загрузки файла", value: s.ghost.hideUploadingFile) { v in FgramSettingsStore.shared.update { $0.ghost.hideUploadingFile = v } }

            let circleCard = self.makeCardGroup(title: "Кружки, игры и контакты")
            self.addToggleRow(to: circleCard, title: "Скрыть статус записи кружка", value: s.ghost.hideRecordingVideoNote) { v in FgramSettingsStore.shared.update { $0.ghost.hideRecordingVideoNote = v } }
            self.addToggleRow(to: circleCard, title: "Скрыть статус загрузки кружка", value: s.ghost.hideUploadingVideoNote) { v in FgramSettingsStore.shared.update { $0.ghost.hideUploadingVideoNote = v } }
            self.addToggleRow(to: circleCard, title: "Скрыть выбор локации", value: s.ghost.hideChoosingLocation) { v in FgramSettingsStore.shared.update { $0.ghost.hideChoosingLocation = v } }
            self.addToggleRow(to: circleCard, title: "Скрыть статус выбора контакта", value: s.ghost.hideChoosingContact) { v in FgramSettingsStore.shared.update { $0.ghost.hideChoosingContact = v } }
            self.addToggleRow(to: circleCard, title: "Скрыть статус игры", value: s.ghost.hidePlayingGame) { v in FgramSettingsStore.shared.update { $0.ghost.hidePlayingGame = v } }

            let readCard = self.makeCardGroup(title: "Прочтение и истории")
            self.addToggleRow(to: readCard, title: "Скрыть статус просмотра историй", value: s.ghost.hideStoryViews) { v in FgramSettingsStore.shared.update { $0.ghost.hideStoryViews = v } }
            self.addToggleRow(to: readCard, title: "Скрыть статус прочтения сообщения", value: s.ghost.hideReadMessages) { v in FgramSettingsStore.shared.update { $0.ghost.hideReadMessages = v } }

        case .profiles:
            let infoCard = self.makeCardGroup(title: "Данные аккаунта и чата")
            self.addToggleRow(to: infoCard, title: "Отображать ID аккаунта в профиле", value: s.profiles.showAccountId) { v in FgramSettingsStore.shared.update { $0.profiles.showAccountId = v } }
            self.addToggleRow(to: infoCard, title: "Отображать DC аккаунта в профиле", value: s.profiles.showAccountDc) { v in FgramSettingsStore.shared.update { $0.profiles.showAccountDc = v } }
            self.addToggleRow(to: infoCard, title: "Отображать дату создания чата в профиле", value: s.profiles.showChatCreationDate) { v in FgramSettingsStore.shared.update { $0.profiles.showChatCreationDate = v } }
            self.addToggleRow(to: infoCard, title: "Отображать точное время захода в сеть", value: s.profiles.showExactLastSeen) { v in FgramSettingsStore.shared.update { $0.profiles.showExactLastSeen = v } }

            let privacyCard = self.makeCardGroup(title: "Приватность и бейджи")
            self.addToggleRow(to: privacyCard, title: "Скрыть номер телефона", value: s.profiles.hidePhoneNumber) { v in FgramSettingsStore.shared.update { $0.profiles.hidePhoneNumber = v } }
            self.addToggleRow(to: privacyCard, title: "Скрыть вкладку подарки", value: s.profiles.hideGiftsTab) { v in FgramSettingsStore.shared.update { $0.profiles.hideGiftsTab = v } }
            self.addToggleRow(to: privacyCard, title: "Значок что вы оба в контактах", value: s.profiles.showMutualContactBadge) { v in FgramSettingsStore.shared.update { $0.profiles.showMutualContactBadge = v } }

        case .tabs:
            let visCard = self.makeCardGroup(title: "Вкладки таббара")
            self.addToggleRow(to: visCard, title: "Скрыть вкладку звонки", value: s.tabs.hideCallsTab) { v in FgramSettingsStore.shared.update { $0.tabs.hideCallsTab = v } }
            self.addToggleRow(to: visCard, title: "Показывать вкладку контакты", value: s.tabs.showContactsTab) { v in FgramSettingsStore.shared.update { $0.tabs.showContactsTab = v } }
            self.addToggleRow(to: visCard, title: "Скрыть вкладку новости", value: s.tabs.hideNewsTab) { v in FgramSettingsStore.shared.update { $0.tabs.hideNewsTab = v } }
            self.addToggleRow(to: visCard, title: "Кнопка поиска рядом с нижним таббаром", value: s.tabs.showSearchNearTabBar) { v in FgramSettingsStore.shared.update { $0.tabs.showSearchNearTabBar = v } }

            let sizeCard = self.makeCardGroup(title: "Геометрия панели")
            self.addSliderRow(to: sizeCard, title: "Высота панели", value: Float(s.tabs.panelHeightOffset), min: -12, max: 16, format: { "\(Int($0)) pt" }) { v in
                FgramSettingsStore.shared.update { $0.tabs.panelHeightOffset = Double(v) }
            }
            self.appendSeparatorIfNeeded(to: sizeCard)
            let p = self.palette()
            let widthSeg = FgramClosureSegment(
                items: ["Узкая", "Стандарт", "Широкая"],
                selectedIndex: FgramTabWidthPreset.allCases.firstIndex(of: s.tabs.panelWidthPreset) ?? 1
            ) { idx in
                FgramSettingsStore.shared.update { $0.tabs.panelWidthPreset = FgramTabWidthPreset.allCases[idx] }
            }
            widthSeg.selectedSegmentTintColor = p.accent
            widthSeg.setTitleTextAttributes([.foregroundColor: p.accentForeground], for: .selected)
            widthSeg.setTitleTextAttributes([.foregroundColor: p.primaryText], for: .normal)
            let wBox = UIView()
            widthSeg.translatesAutoresizingMaskIntoConstraints = false
            wBox.addSubview(widthSeg)
            NSLayoutConstraint.activate([
                widthSeg.topAnchor.constraint(equalTo: wBox.topAnchor, constant: 12),
                widthSeg.bottomAnchor.constraint(equalTo: wBox.bottomAnchor, constant: -12),
                widthSeg.leadingAnchor.constraint(equalTo: wBox.leadingAnchor, constant: 14),
                widthSeg.trailingAnchor.constraint(equalTo: wBox.trailingAnchor, constant: -14),
            ])
            sizeCard.addArrangedSubview(wBox)

        case .folders:
            let card = self.makeCardGroup(title: "Расположение и поведение")
            self.addToggleRow(to: card, title: "Переместить список папок к нижнему таббару", value: s.folders.moveFoldersToBottom) { v in FgramSettingsStore.shared.update { $0.folders.moveFoldersToBottom = v } }
            self.addToggleRow(to: card, title: "Скрыть папку «Все чаты»", value: s.folders.hideAllChatsFolder) { v in FgramSettingsStore.shared.update { $0.folders.hideAllChatsFolder = v } }
            self.addToggleRow(to: card, title: "Открывать последнюю папку при входе", value: s.folders.openLastSelectedFolder) { v in FgramSettingsStore.shared.update { $0.folders.openLastSelectedFolder = v } }

        case .chatList:
            let lookCard = self.makeCardGroup(title: "Вид списка чатов")
            self.addToggleRow(to: lookCard, title: "Компактный список чатов", value: s.chatList.compactRows) { v in FgramSettingsStore.shared.update { $0.chatList.compactRows = v } }
            self.addToggleRow(to: lookCard, title: "Убрать надпись «Чаты» в списке чатов", value: s.chatList.hideChatsTitle) { v in FgramSettingsStore.shared.update { $0.chatList.hideChatsTitle = v } }
            self.addToggleRow(to: lookCard, title: "Убрать Premium значок в списке чатов", value: s.chatList.hidePremiumBadges) { v in FgramSettingsStore.shared.update { $0.chatList.hidePremiumBadges = v } }

            let swipeCard = self.makeCardGroup(title: "Жесты в списке")
            self.addToggleRow(to: swipeCard, title: "Отключить свайп влево для записи сториса", value: s.chatList.disableSwipeLeftForStory) { v in FgramSettingsStore.shared.update { $0.chatList.disableSwipeLeftForStory = v } }
            self.addToggleRow(to: swipeCard, title: "Отключить свайп для взаимодействия с чатом", value: s.chatList.disableChatSwipeActions) { v in FgramSettingsStore.shared.update { $0.chatList.disableChatSwipeActions = v } }
            self.addToggleRow(to: swipeCard, title: "Удаление свайпом", value: s.chatList.swipeToDelete) { v in FgramSettingsStore.shared.update { $0.chatList.swipeToDelete = v } }

        case .stories:
            let card = self.makeCardGroup(title: "Истории")
            self.addToggleRow(to: card, title: "Скрыть шторку сторисов в списке чатов", value: s.stories.hideStoriesBar) { v in FgramSettingsStore.shared.update { $0.stories.hideStoriesBar = v } }
            self.addToggleRow(to: card, title: "Репост в историю", value: s.stories.allowRepostToStory) { v in FgramSettingsStore.shared.update { $0.stories.allowRepostToStory = v } }

        case .camera:
            let modesCard = self.makeCardGroup(title: "Режимы камеры")
            self.addToggleRow(to: modesCard, title: "Картинка в картинке", value: s.camera.pictureInPicture) { v in FgramSettingsStore.shared.update { $0.camera.pictureInPicture = v } }
            self.addToggleRow(to: modesCard, title: "Кружок с задней камеры", value: s.camera.rearCameraVideoNote) { v in FgramSettingsStore.shared.update { $0.camera.rearCameraVideoNote = v } }
            self.addToggleRow(to: modesCard, title: "Камера в галерее", value: s.camera.cameraInGallery) { v in FgramSettingsStore.shared.update { $0.camera.cameraInGallery = v } }

            let optCard = self.makeCardGroup(title: "Оптика и приватность")
            self.addToggleRow(to: optCard, title: "Статичный зум", value: s.camera.staticZoom) { v in FgramSettingsStore.shared.update { $0.camera.staticZoom = v } }
            self.addToggleRow(to: optCard, title: "Очищать метаданные", value: s.camera.stripMetadata) { v in FgramSettingsStore.shared.update { $0.camera.stripMetadata = v } }

        case .messages:
            let deletedCard = self.makeCardGroup(title: "Удалённые и история правок")
            self.addToggleRow(to: deletedCard, title: "Показывать удалённые сообщения в чате", value: s.messages.showDeletedMessages) { v in FgramSettingsStore.shared.update { $0.messages.showDeletedMessages = v } }
            self.addToggleRow(to: deletedCard, title: "Не отображать мои удалённые сообщения", value: s.messages.hideMyDeletedMessages) { v in FgramSettingsStore.shared.update { $0.messages.hideMyDeletedMessages = v } }
            self.addToggleRow(to: deletedCard, title: "Не отображать удалённые сообщения от ботов", value: s.messages.hideBotDeletedMessages) { v in FgramSettingsStore.shared.update { $0.messages.hideBotDeletedMessages = v } }
            self.addSliderRow(to: deletedCard, title: "Прозрачность удалённых сообщений", value: Float(s.messages.deletedMessagesOpacity), min: 0.15, max: 1.0, format: { "\(Int($0 * 100))%" }) { v in
                FgramSettingsStore.shared.update { $0.messages.deletedMessagesOpacity = Double(v) }
            }
            self.addToggleRow(to: deletedCard, title: "Показывать оригинальный текст изменённых сообщений", value: s.messages.showOriginalTextInEdited) { v in FgramSettingsStore.shared.update { $0.messages.showOriginalTextInEdited = v } }

            let sendCard = self.makeCardGroup(title: "Отправка, ввод и черновики")
            self.addToggleRow(to: sendCard, title: "Отмена отправки сообщения", subtitle: "Крестик вместо микрофона на 1.8 с после нажатия «Отправить»", value: FgramExtraSettingsStore.shared.cancelSendDelayEnabled) { v in
                FgramExtraSettingsStore.shared.cancelSendDelayEnabled = v
            }
            self.addToggleRow(to: sendCard, title: "Отправлять сообщение по кнопке ввода на клавиатуре", value: s.messages.sendWithReturnKey) { v in FgramSettingsStore.shared.update { $0.messages.sendWithReturnKey = v } }
            self.addToggleRow(to: sendCard, title: "Счётчик символов в сообщениях", value: s.messages.showCharacterCounter) { v in FgramSettingsStore.shared.update { $0.messages.showCharacterCounter = v } }
            self.addToggleRow(to: sendCard, title: "Двойной тап по сообщению вызывает его редактирование", value: s.messages.doubleTapToEdit) { v in FgramSettingsStore.shared.update { $0.messages.doubleTapToEdit = v } }
            self.addActionRow(to: sendCard, title: "История черновиков", subtitle: "Просмотр и восстановление сохранённых черновиков") { [weak self] in
                self?.push(FgramDraftsController())
            }

            let mediaCard = self.makeCardGroup(title: "Медиа, стикеры и скорость")
            self.addSliderRow(to: mediaCard, title: "Качество фотографий", value: Float(s.messages.photoQualityPercent), min: 40, max: 100, format: { "\(Int($0))%" }) { v in
                FgramSettingsStore.shared.update { $0.messages.photoQualityPercent = Int(v) }
            }
            self.addSliderRow(to: mediaCard, title: "Размер стикеров", value: Float(s.messages.stickerSizeScale), min: 0.5, max: 1.4, format: { "\(Int($0 * 100))%" }) { v in
                FgramSettingsStore.shared.update { $0.messages.stickerSizeScale = Double(v) }
            }
            self.addToggleRow(to: mediaCard, title: "Отображать время отправки на стикере", value: s.messages.showStickerSendTime) { v in FgramSettingsStore.shared.update { $0.messages.showStickerSendTime = v } }
            self.addToggleRow(to: mediaCard, title: "Сохранять одноразовые сообщения", value: s.messages.saveOneTimeMedia) { v in FgramSettingsStore.shared.update { $0.messages.saveOneTimeMedia = v } }
            self.addToggleRow(to: mediaCard, title: "Ускорить отправку файлов", value: s.messages.boostUploadSpeed) { v in FgramSettingsStore.shared.update { $0.messages.boostUploadSpeed = v } }
            self.addToggleRow(to: mediaCard, title: "Ускорить скачивание файлов", value: s.messages.boostDownloadSpeed) { v in FgramSettingsStore.shared.update { $0.messages.boostDownloadSpeed = v } }

            let viewCard = self.makeCardGroup(title: "Вид сообщений и свайпы")
            self.addToggleRow(to: viewCard, title: "Отображать секунды на сообщениях", value: s.messages.showSecondsInTimestamp) { v in FgramSettingsStore.shared.update { $0.messages.showSecondsInTimestamp = v } }
            self.addToggleRow(to: viewCard, title: "Убрать анимацию удаления сообщений", value: s.messages.disableDeleteAnimation) { v in FgramSettingsStore.shared.update { $0.messages.disableDeleteAnimation = v } }
            self.addToggleRow(to: viewCard, title: "Скрыть реакции", value: s.messages.hideReactions) { v in FgramSettingsStore.shared.update { $0.messages.hideReactions = v } }
            self.addToggleRow(to: viewCard, title: "Отключить свайпы между топиками", value: s.messages.disableTopicSwipes) { v in FgramSettingsStore.shared.update { $0.messages.disableTopicSwipes = v } }
            self.addToggleRow(to: viewCard, title: "Отключить свайпы между каналами", value: s.messages.disableChannelSwipes) { v in FgramSettingsStore.shared.update { $0.messages.disableChannelSwipes = v } }
            self.addToggleRow(to: viewCard, title: "Светлая обводка на сообщениях", value: s.messages.lightMessageBorder) { v in FgramSettingsStore.shared.update { $0.messages.lightMessageBorder = v } }
            self.addToggleRow(to: viewCard, title: "Сделать сообщения полупрозрачными", value: s.messages.semiTransparentMessages) { v in FgramSettingsStore.shared.update { $0.messages.semiTransparentMessages = v } }
            self.addToggleRow(to: viewCard, title: "Сделать сообщения прозрачными", value: s.messages.transparentMessages) { v in FgramSettingsStore.shared.update { $0.messages.transparentMessages = v } }

        case .voice:
            let recCard = self.makeCardGroup(title: "Запись и микрофон")
            self.addToggleRow(to: recCard, title: "Использовать встроенный микрофон устройства", value: s.voice.useBuiltInMic) { v in FgramSettingsStore.shared.update { $0.voice.useBuiltInMic = v } }
            self.addToggleRow(to: recCard, title: "Запись сразу одноразовые", value: s.voice.recordOneTimeByDefault) { v in FgramSettingsStore.shared.update { $0.voice.recordOneTimeByDefault = v } }

            let playCard = self.makeCardGroup(title: "Воспроизведение и текст")
            self.addToggleRow(to: playCard, title: "Не прослушивать следующее голосовое", value: s.voice.disableAutoPlayNextVoice) { v in FgramSettingsStore.shared.update { $0.voice.disableAutoPlayNextVoice = v } }
            self.addToggleRow(to: playCard, title: "Транскрибировать голосовые через Apple Speech", value: s.voice.transcribeViaAppleSpeech) { v in FgramSettingsStore.shared.update { $0.voice.transcribeViaAppleSpeech = v } }

        case .plugins:
            break
        }
    }
}

private final class FgramClosureSlider: UISlider {
    private let onChanged: (Float) -> Void

    init(min: Float, max: Float, value: Float, onChanged: @escaping (Float) -> Void) {
        self.onChanged = onChanged
        super.init(frame: .zero)
        self.minimumValue = min
        self.maximumValue = max
        self.value = value
        self.addTarget(self, action: #selector(self.valueDidChange), for: .valueChanged)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func valueDidChange() {
        self.onChanged(self.value)
    }
}

private final class FgramClosureSegment: UISegmentedControl {
    private let onSelect: (Int) -> Void

    init(items: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) {
        self.onSelect = onSelect
        super.init(items: items)
        self.selectedSegmentIndex = selectedIndex
        self.addTarget(self, action: #selector(self.didSelect), for: .valueChanged)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func didSelect() {
        self.onSelect(self.selectedSegmentIndex)
    }
}

private final class FgramRowButton: UIControl {
    private let onTap: () -> Void

    init(onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        self.addTarget(self, action: #selector(self.handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        self.onTap()
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.6 : 1.0
        }
    }
}
