import AsyncDisplayKit
import Display
import FgramCore
import UIKit

/// Monochrome screen displaying saved draft history across chats with copy & delete actions.
public final class FgramDraftsController: ViewController {
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let backButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)
    private let headerLabel = UILabel()
    private let cardsStack = UIStackView()

    public init() {
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .default
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func displayNodeDidLoad() {
        super.displayNodeDidLoad()
        self.setupHierarchy()
        self.reloadDrafts()
        self.applyPalette()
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
        headerRow.spacing = 10

        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        self.backButton.layer.cornerRadius = 18
        self.backButton.layer.borderWidth = 1
        self.backButton.translatesAutoresizingMaskIntoConstraints = false
        self.backButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.heightAnchor.constraint(equalToConstant: 36).isActive = true
        self.backButton.addTarget(self, action: #selector(self.handleBack), for: .touchUpInside)

        self.headerLabel.text = "История черновиков"
        self.headerLabel.font = UIFont.systemFont(ofSize: 21, weight: .bold)

        self.clearButton.setImage(UIImage(systemName: "trash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        self.clearButton.layer.cornerRadius = 18
        self.clearButton.layer.borderWidth = 1
        self.clearButton.translatesAutoresizingMaskIntoConstraints = false
        self.clearButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        self.clearButton.heightAnchor.constraint(equalToConstant: 36).isActive = true
        self.clearButton.addTarget(self, action: #selector(self.handleClearAll), for: .touchUpInside)

        headerRow.addArrangedSubview(self.backButton)
        headerRow.addArrangedSubview(self.headerLabel)
        headerRow.addArrangedSubview(self.clearButton)
        self.contentStack.addArrangedSubview(headerRow)

        self.cardsStack.axis = .vertical
        self.cardsStack.spacing = 10
        self.contentStack.addArrangedSubview(self.cardsStack)
    }

    @objc private func handleBack() {
        self.dismiss(completion: nil)
    }

    @objc private func handleClearAll() {
        let alert = UIAlertController(title: "Очистить черновики?", message: "История всех сохранённых черновиков будет удалена.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Очистить", style: .destructive) { [weak self] _ in
            FgramDraftHistoryStore.shared.clearDrafts(for: nil)
            self?.reloadDrafts()
        })
        self.present(alert, animated: true)
    }

    private func applyPalette() {
        let p = self.palette()
        self.displayNode.backgroundColor = p.background
        self.scrollView.backgroundColor = p.background
        self.headerLabel.textColor = p.primaryText
        for btn in [self.backButton, self.clearButton] {
            btn.backgroundColor = p.cardSurface
            btn.tintColor = p.primaryText
            btn.layer.borderColor = p.hairlineBorder.cgColor
        }
        self.setStatusBarStyle(p.isDark ? .White : .Black, animated: false)
    }

    private func reloadDrafts() {
        for sub in self.cardsStack.arrangedSubviews {
            self.cardsStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        let p = self.palette()
        let drafts = FgramDraftHistoryStore.shared.allDrafts()
        if drafts.isEmpty {
            let emptyCard = UIView()
            emptyCard.backgroundColor = p.cardSurface
            emptyCard.layer.cornerRadius = 20
            emptyCard.layer.cornerCurve = .continuous
            emptyCard.layer.borderWidth = 1
            emptyCard.layer.borderColor = p.hairlineBorder.cgColor

            let lbl = UILabel()
            lbl.text = "История черновиков пока пуста.\nНедописанные сообщения из чатов будут автоматически сохраняться здесь."
            lbl.font = UIFont.systemFont(ofSize: 14, weight: .regular)
            lbl.textColor = p.secondaryText
            lbl.numberOfLines = 0
            lbl.textAlignment = .center
            lbl.translatesAutoresizingMaskIntoConstraints = false
            emptyCard.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 24),
                lbl.bottomAnchor.constraint(equalTo: emptyCard.bottomAnchor, constant: -24),
                lbl.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 18),
                lbl.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -18),
            ])
            self.cardsStack.addArrangedSubview(emptyCard)
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM HH:mm"

        for draft in drafts {
            let card = UIView()
            card.backgroundColor = p.cardSurface
            card.layer.cornerRadius = 18
            card.layer.cornerCurve = .continuous
            card.layer.borderWidth = 1
            card.layer.borderColor = p.hairlineBorder.cgColor

            let topMeta = UIStackView()
            topMeta.axis = .horizontal
            topMeta.distribution = .equalSpacing

            let chatLabel = UILabel()
            chatLabel.text = draft.chatTitle
            chatLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .bold)
            chatLabel.textColor = p.primaryText

            let dateLabel = UILabel()
            dateLabel.text = formatter.string(from: Date(timeIntervalSince1970: draft.updatedAt))
            dateLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            dateLabel.textColor = p.secondaryText

            topMeta.addArrangedSubview(chatLabel)
            topMeta.addArrangedSubview(dateLabel)

            let bodyLabel = UILabel()
            bodyLabel.text = draft.text
            bodyLabel.font = UIFont.systemFont(ofSize: 14.5, weight: .regular)
            bodyLabel.textColor = p.primaryText
            bodyLabel.numberOfLines = 4

            let actionsRow = UIStackView()
            actionsRow.axis = .horizontal
            actionsRow.spacing = 8

            let copyBtn = FgramClosureButton(title: "Копировать") { [weak self] in
                UIPasteboard.general.string = draft.text
                let feedback = UINotificationFeedbackGenerator()
                feedback.notificationOccurred(.success)
                let alert = UIAlertController(title: nil, message: "Текст черновика скопирован", preferredStyle: .alert)
                self?.present(alert, animated: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    alert.dismiss(animated: true)
                }
            }
            copyBtn.backgroundColor = p.accent
            copyBtn.setTitleColor(p.accentForeground, for: .normal)
            copyBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            copyBtn.layer.cornerRadius = 11
            copyBtn.heightAnchor.constraint(equalToConstant: 32).isActive = true

            let delBtn = FgramClosureButton(title: "Удалить") { [weak self] in
                FgramDraftHistoryStore.shared.deleteDraft(id: draft.id)
                self?.reloadDrafts()
            }
            delBtn.backgroundColor = p.cardHighlightSurface
            delBtn.setTitleColor(p.primaryText, for: .normal)
            delBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            delBtn.layer.cornerRadius = 11
            delBtn.heightAnchor.constraint(equalToConstant: 32).isActive = true

            actionsRow.addArrangedSubview(copyBtn)
            actionsRow.addArrangedSubview(delBtn)
            actionsRow.distribution = .fillEqually

            let vStack = UIStackView(arrangedSubviews: [topMeta, bodyLabel, actionsRow])
            vStack.axis = .vertical
            vStack.spacing = 8
            vStack.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(vStack)
            NSLayoutConstraint.activate([
                vStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
                vStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
                vStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                vStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            ])
            self.cardsStack.addArrangedSubview(card)
        }
    }
}

private final class FgramClosureButton: UIButton {
    private let onTap: () -> Void

    init(title: String, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        self.setTitle(title, for: .normal)
        self.addTarget(self, action: #selector(self.didTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func didTap() {
        self.onTap()
    }
}
