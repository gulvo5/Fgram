import FgramCore
import UIKit

/// Minimalist black & white pill switch matching Fgram's bento controls.
final class FgramSwitchControl: UIControl {
    var isOn: Bool {
        didSet {
            if oldValue != self.isOn {
                self.updateAppearance(animated: true)
            }
        }
    }

    var onToggle: ((Bool) -> Void)?
    private var palette: FgramMonochromePalette = .darkAmoled

    private let trackView = UIView()
    private let thumbView = UIView()
    private let glyphView = UIImageView()

    init(isOn: Bool = false) {
        self.isOn = isOn
        super.init(frame: CGRect(x: 0, y: 0, width: 52, height: 30))
        self.translatesAutoresizingMaskIntoConstraints = false
        self.widthAnchor.constraint(equalToConstant: 52).isActive = true
        self.heightAnchor.constraint(equalToConstant: 30).isActive = true
        self.setContentHuggingPriority(.required, for: .horizontal)
        self.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.setupViews()
        self.updateAppearance(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: 52, height: 30)
    }

    private func setupViews() {
        self.trackView.layer.cornerRadius = 15
        self.trackView.layer.borderWidth = 1.5
        self.trackView.isUserInteractionEnabled = false
        self.addSubview(self.trackView)

        self.thumbView.layer.cornerRadius = 11.5
        self.thumbView.isUserInteractionEnabled = false
        self.trackView.addSubview(self.thumbView)

        self.glyphView.contentMode = .scaleAspectFit
        self.thumbView.addSubview(self.glyphView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap))
        self.addGestureRecognizer(tap)
    }

    func applyPalette(_ palette: FgramMonochromePalette) {
        self.palette = palette
        self.updateAppearance(animated: false)
    }

    @objc private func handleTap() {
        self.isOn.toggle()
        self.sendActions(for: .valueChanged)
        self.onToggle?(self.isOn)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.trackView.frame = self.bounds
        let thumbSize: CGFloat = 23
        let y = (self.bounds.height - thumbSize) * 0.5
        let x = self.isOn ? (self.bounds.width - thumbSize - 3.5) : 3.5
        self.thumbView.frame = CGRect(x: x, y: y, width: thumbSize, height: thumbSize)
        self.glyphView.frame = self.thumbView.bounds.insetBy(dx: 5, dy: 5)
    }

    private func updateAppearance(animated: Bool) {
        let apply = {
            if self.isOn {
                self.trackView.backgroundColor = self.palette.accent
                self.trackView.layer.borderColor = self.palette.accent.cgColor
                self.thumbView.backgroundColor = self.palette.accentForeground
                self.glyphView.tintColor = self.palette.accent
                self.glyphView.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
            } else {
                self.trackView.backgroundColor = self.palette.cardHighlightSurface
                self.trackView.layer.borderColor = self.palette.hairlineBorder.cgColor
                self.thumbView.backgroundColor = self.palette.secondaryText
                self.glyphView.tintColor = self.palette.cardSurface
                self.glyphView.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))
            }
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut], animations: apply)
        } else {
            apply()
        }
    }
}

/// Monochrome Bento tile card with subtle background watermark glyph and optional inline switch.
final class FgramBentoTileView: UIControl {
    private let watermarkView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var toggleControl: FgramSwitchControl?
    private var onCardTap: (() -> Void)?
    private var palette: FgramMonochromePalette = .darkAmoled

    init(
        title: String,
        subtitle: String,
        symbolName: String,
        hasToggle: Bool = false,
        isOn: Bool = false,
        onToggle: ((Bool) -> Void)? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.onCardTap = onTap
        super.init(frame: .zero)

        self.layer.cornerRadius = 22
        self.layer.cornerCurve = .continuous
        self.layer.borderWidth = 1.0
        self.clipsToBounds = true

        self.watermarkView.image = UIImage(
            systemName: symbolName,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 64, weight: .regular)
        )
        self.watermarkView.contentMode = .scaleAspectFit
        self.watermarkView.isUserInteractionEnabled = false
        self.addSubview(self.watermarkView)

        self.titleLabel.text = title
        self.titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        self.titleLabel.numberOfLines = 2
        self.titleLabel.isUserInteractionEnabled = false
        self.addSubview(self.titleLabel)

        self.subtitleLabel.text = subtitle
        self.subtitleLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        self.subtitleLabel.numberOfLines = 2
        self.subtitleLabel.isUserInteractionEnabled = false
        self.addSubview(self.subtitleLabel)

        if hasToggle {
            let toggle = FgramSwitchControl(isOn: isOn)
            toggle.onToggle = onToggle
            self.toggleControl = toggle
            self.addSubview(toggle)
        }

        self.setupConstraints(hasToggle: hasToggle)
        self.addTarget(self, action: #selector(self.handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupConstraints(hasToggle: Bool) {
        self.watermarkView.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        var constraints: [NSLayoutConstraint] = [
            self.watermarkView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: 10),
            self.watermarkView.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: 12),
            self.watermarkView.widthAnchor.constraint(equalToConstant: 82),
            self.watermarkView.heightAnchor.constraint(equalToConstant: 82),

            self.titleLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 16),
            self.titleLabel.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -16),

            self.subtitleLabel.topAnchor.constraint(equalTo: self.titleLabel.bottomAnchor, constant: 3),
            self.subtitleLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 16),
            self.subtitleLabel.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -16),
            self.subtitleLabel.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -15),
        ]

        if let toggle = self.toggleControl, hasToggle {
            toggle.translatesAutoresizingMaskIntoConstraints = false
            constraints.append(contentsOf: [
                toggle.topAnchor.constraint(equalTo: self.topAnchor, constant: 13),
                toggle.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -13),
                self.titleLabel.topAnchor.constraint(greaterThanOrEqualTo: toggle.bottomAnchor, constant: 14),
            ])
        } else {
            constraints.append(
                self.titleLabel.topAnchor.constraint(greaterThanOrEqualTo: self.topAnchor, constant: 22)
            )
        }
        NSLayoutConstraint.activate(constraints)
    }

    func setToggleState(_ isOn: Bool) {
        self.toggleControl?.isOn = isOn
        self.updateColors()
    }

    func applyPalette(_ palette: FgramMonochromePalette) {
        self.palette = palette
        self.toggleControl?.applyPalette(palette)
        self.updateColors()
    }

    private func updateColors() {
        let activeHighlight = self.toggleControl?.isOn == true
        self.backgroundColor = activeHighlight ? self.palette.cardHighlightSurface : self.palette.cardSurface
        self.layer.borderColor = (activeHighlight ? self.palette.accent.withAlphaComponent(0.28) : self.palette.hairlineBorder).cgColor
        self.titleLabel.textColor = self.palette.primaryText
        self.subtitleLabel.textColor = self.palette.secondaryText
        self.watermarkView.tintColor = self.palette.watermarkTint
    }

    @objc private func handleTap() {
        if let toggle = self.toggleControl, self.onCardTap == nil {
            let next = !toggle.isOn
            toggle.isOn = next
            toggle.onToggle?(next)
            self.updateColors()
            return
        }
        self.onCardTap?()
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.14) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            }
        }
    }
}
