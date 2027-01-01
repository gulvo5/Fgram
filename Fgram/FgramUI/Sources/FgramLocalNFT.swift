import UIKit
import PhotosUI

private struct LocalGift: Codable {
    let id: UUID
    let name: String
    let symbol: String
    let number: Int
    let color: Int
    let artwork: Data?
    // Optional so collections saved before marketplace import still decode.
    var telegramGiftId: Int64? = nil
    var innerRGB: UInt32? = nil
    var outerRGB: UInt32? = nil

    private static func rgb(_ value: UInt32) -> UIColor {
        return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    var highlight: UIColor { innerRGB.map(Self.rgb) ?? tint }

    static let colors: [UIColor] = [
        UIColor(white: 0.30, alpha: 1),
        UIColor(red: 0.39, green: 0.28, blue: 0.69, alpha: 1),
        UIColor(red: 0.05, green: 0.46, blue: 0.42, alpha: 1),
        UIColor(red: 0.72, green: 0.31, blue: 0.19, alpha: 1),
        UIColor(red: 0.69, green: 0.23, blue: 0.44, alpha: 1)
    ]
    var tint: UIColor {
        if let outerRGB { return Self.rgb(outerRGB) }
        return Self.colors.indices.contains(color) ? Self.colors[color] : Self.colors[0]
    }
    var title: String { "\(name) #\(number)" }

    func image() -> UIImage {
        let size = CGSize(width: 80, height: 80)
        let bounds = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            UIBezierPath(roundedRect: bounds, cornerRadius: 22).addClip()
            tint.setFill()
            renderer.fill(bounds)
            if let artwork, let photo = UIImage(data: artwork) {
                if telegramGiftId != nil {
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [highlight.cgColor, tint.cgColor] as CFArray, locations: [0, 1]) {
                        let center = CGPoint(x: 40, y: 40)
                        renderer.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 55, options: [.drawsAfterEndLocation])
                    }
                    photo.draw(in: bounds.insetBy(dx: 4, dy: 4))
                } else {
                    photo.draw(in: bounds)
                }
            } else {
                let text = symbol as NSString
                let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 45), .foregroundColor: UIColor.white]
                let measured = text.size(withAttributes: style)
                text.draw(at: CGPoint(x: (80 - measured.width) / 2, y: (80 - measured.height) / 2), withAttributes: style)
            }
        }
    }
}

private struct LocalCollection: Codable {
    var gifts: [LocalGift] = []
    var pins: [UUID] = []
    var background: UUID?
    static let changed = Notification.Name("FgramLocalCollectionChanged")

    static func location(_ account: Int64) throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return directory.appendingPathComponent("fgram-collectibles-\(account).json")
    }

    static func load(_ account: Int64) throws -> Self {
        let url = try location(account)
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func save(_ account: Int64) throws {
        try JSONEncoder().encode(self).write(to: Self.location(account), options: [.atomic, .completeFileProtection])
        NotificationCenter.default.post(name: Self.changed, object: account)
    }
}

/// A local decoration only. No Telegram gift reference or ownership record is created.
public final class FgramCollectibleCover: UIView {
    private var account: Int64?
    private var avatar = CGRect.zero
    private let wash = CAGradientLayer()
    private var patterns: [UIImageView] = []
    private var badges: [UIImageView] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(wash)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: LocalCollection.changed, object: nil)
    }

    public required init?(coder: NSCoder) { fatalError() }

    public func update(account: Int64?, avatar: CGRect) {
        if self.account != account {
            self.account = account
            reload()
        }
        if self.avatar != avatar {
            self.avatar = avatar
            setNeedsLayout()
        }
    }

    @objc private func reload() {
        (patterns + badges).forEach { $0.removeFromSuperview() }
        patterns.removeAll()
        badges.removeAll()
        wash.colors = nil
        guard let account, let data = try? LocalCollection.load(account) else { return }
        if let background = data.gifts.first(where: { $0.id == data.background }) {
            wash.colors = [background.tint.withAlphaComponent(0.52).cgColor, background.highlight.withAlphaComponent(0.32).cgColor, background.tint.withAlphaComponent(0).cgColor]
            let image = background.image()
            for _ in 0 ..< 20 {
                let tile = UIImageView(image: image)
                tile.alpha = 0.16
                addSubview(tile)
                patterns.append(tile)
            }
        }
        for id in data.pins.prefix(3) {
            guard let gift = data.gifts.first(where: { $0.id == id }) else { continue }
            let tile = UIImageView(image: gift.image())
            tile.layer.shadowOpacity = 0.16
            tile.layer.shadowOffset = CGSize(width: 0, height: 3)
            tile.layer.shadowRadius = 4
            tile.isAccessibilityElement = true
            tile.accessibilityLabel = "Локальный NFT, " + gift.title
            addSubview(tile)
            badges.append(tile)
        }
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.frame = bounds
        CATransaction.commit()
        for (index, tile) in patterns.enumerated() {
            let row = index / 5
            tile.bounds.size = CGSize(width: 24, height: 24)
            tile.center = CGPoint(x: bounds.width * (CGFloat(index % 5) + (row % 2 == 0 ? 0.27 : 0.73)) / 5, y: avatar.midY + CGFloat(row - 2) * 44)
            tile.transform = CGAffineTransform(rotationAngle: row % 2 == 0 ? 0.21 : -0.21)
        }
        let side = min(42, max(22, avatar.width * 0.39))
        for (index, badge) in badges.enumerated() {
            let direction: CGFloat = index == 1 ? -1 : 1
            let x = avatar.midX + direction * (avatar.width / 2 + side * (index == 2 ? 1.65 : 0.92))
            badge.bounds.size = CGSize(width: side, height: side)
            badge.center = CGPoint(x: min(bounds.width - side / 2, max(side / 2, x)), y: avatar.midY + (index == 2 ? side * 0.95 : -side * 0.23))
            badge.transform = CGAffineTransform(rotationAngle: direction * 0.12)
        }
    }
}

final class FgramNFTGallery: UITableViewController {
    private let account: Int64
    private var data = LocalCollection()

    init(account: Int64) {
        self.account = account
        super.init(style: .grouped)
        self.title = "Локальные NFT"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        tableView.rowHeight = 78
        do {
            data = try LocalCollection.load(account)
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(createGift))
        } catch {
            navigationItem.prompt = "Коллекция недоступна. Открой её ещё раз."
        }
    }

    @objc private func close() { dismiss(animated: true) }

    private func change(_ update: (inout LocalCollection) -> Void) {
        do {
            var next = try LocalCollection.load(account)
            update(&next)
            try next.save(account)
            data = next
            tableView.reloadData()
        } catch {
            showError("Не удалось сохранить коллекцию на устройстве.")
        }
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "Локальные NFT", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { data.gifts.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        data.gifts.isEmpty ? "Нажми «+», чтобы создать первый подарок" : "Моя коллекция · \(data.gifts.count)"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Только на этом устройстве. Это оформление профиля без выпуска токена и привязки к Telegram. Нажми на подарок, чтобы закрепить его или выбрать для фона."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "gift") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "gift")
        let gift = data.gifts[indexPath.row]
        cell.textLabel?.text = gift.title
        var flags = [gift.telegramGiftId == nil ? "Локальный NFT" : "Локальная копия"]
        if data.pins.contains(gift.id) { flags.append("Закреплён") }
        if data.background == gift.id { flags.append("Фон") }
        cell.detailTextLabel?.text = flags.joined(separator: " · ")
        cell.detailTextLabel?.textColor = .gray
        cell.imageView?.image = UIGraphicsImageRenderer(size: CGSize(width: 54, height: 54)).image { _ in
            gift.image().draw(in: CGRect(x: 0, y: 0, width: 54, height: 54))
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let gift = data.gifts[indexPath.row]
        let pinned = data.pins.contains(gift.id)
        let background = data.background == gift.id
        let menu = UIAlertController(title: gift.title, message: "Локальный NFT", preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: pinned ? "Открепить" : "Закрепить в профиле", style: .default) { [weak self] _ in
            guard let self else { return }
            if !pinned && self.data.pins.count >= 3 {
                self.showError("Можно закрепить три подарка. Сначала открепи один из них.")
                return
            }
            self.change { collection in
                collection.pins.removeAll { $0 == gift.id }
                if !pinned { collection.pins.insert(gift.id, at: 0) }
            }
        })
        menu.addAction(UIAlertAction(title: background ? "Убрать фон" : "Поставить на фон профиля", style: .default) { [weak self] _ in
            self?.change { $0.background = background ? nil : gift.id }
        })
        menu.addAction(UIAlertAction(title: "Удалить", style: .destructive) { [weak self] _ in
            let alert = UIAlertController(title: "Удалить \(gift.title)?", message: "Подарок исчезнет из коллекции и профиля.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            alert.addAction(UIAlertAction(title: "Удалить", style: .destructive) { [weak self] _ in
                self?.change {
                    $0.gifts.removeAll { $0.id == gift.id }
                    $0.pins.removeAll { $0 == gift.id }
                    if $0.background == gift.id { $0.background = nil }
                }
            })
            self?.present(alert, animated: true)
        })
        menu.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        menu.popoverPresentationController?.sourceView = tableView
        menu.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
        present(menu, animated: true)
    }

    @objc private func createGift() {
        let menu = UIAlertController(title: "Новый локальный NFT", message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Из эмодзи", style: .default) { [weak self] _ in self?.details(art: nil) })
        if #available(iOS 14.0, *) {
            menu.addAction(UIAlertAction(title: "Из фотографии", style: .default) { [weak self] _ in
                var configuration = PHPickerConfiguration()
                configuration.filter = .images
                configuration.selectionLimit = 1
                let picker = PHPickerViewController(configuration: configuration)
                picker.delegate = self
                self?.present(picker, animated: true)
            })
        }
        menu.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        menu.popoverPresentationController?.sourceView = view
        menu.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.maxX - 40, y: view.bounds.minY + view.safeAreaInsets.top, width: 1, height: 1)
        present(menu, animated: true)
    }

    private func details(art: Data?) {
        let form = UIAlertController(title: "Новый локальный NFT", message: "Заполни поля и нажми на цвет, чтобы создать подарок.", preferredStyle: .alert)
        form.addTextField { $0.placeholder = "Название" }
        if art == nil { form.addTextField { $0.placeholder = "Эмодзи, например 💎" } }
        form.addTextField {
            $0.placeholder = "Номер или авто"
            $0.keyboardType = .numberPad
        }
        for (index, name) in ["Графит", "Аметист", "Мята", "Янтарь", "Роза"].enumerated() {
            form.addAction(UIAlertAction(title: name, style: .default) { [weak self, weak form] _ in
                guard let self, let fields = form?.textFields else { return }
                let name = String((fields[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                let symbol = art == nil ? String((fields[1].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)) : ""
                let number = Int(fields.last?.text ?? "") ?? 0
                self.change { collection in
                    let next = (collection.gifts.map { $0.number }.max() ?? 0) % 999999999 + 1
                    let gift = LocalGift(id: UUID(), name: name.isEmpty ? "Подарок" : name, symbol: symbol.isEmpty ? "💎" : symbol, number: (1...999999999).contains(number) ? number : next, color: index, artwork: art)
                    collection.gifts.insert(gift, at: 0)
                }
            })
        }
        form.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(form, animated: true)
    }
}

@available(iOS 14.0, *)
extension FgramNFTGallery: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let provider = results.first?.itemProvider else { return }
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    guard let image = object as? UIImage, min(image.size.width, image.size.height) > 0 else {
                        self.showError("Не удалось открыть изображение.")
                        return
                    }
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = 1
                    let art = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).pngData { _ in
                        let scale = 256 / min(image.size.width, image.size.height)
                        let width = image.size.width * scale
                        let height = image.size.height * scale
                        image.draw(in: CGRect(x: (256 - width) / 2, y: (256 - height) / 2, width: width, height: height))
                    }
                    self.details(art: art)
                }
            }
        }
    }
}

public final class FgramNFTStrip: UIControl {
    private let account: Int64
    private let titleLabel = UILabel()
    private let previews = UIStackView()

    public init(account: Int64) {
        self.account = account
        super.init(frame: .zero)
        layer.cornerRadius = 16
        backgroundColor = UIColor(white: 0.5, alpha: 0.13)
        isAccessibilityElement = true
        accessibilityTraits = .button
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.75
        previews.axis = .horizontal
        previews.spacing = 4
        previews.isUserInteractionEnabled = false
        let stack = UIStackView(arrangedSubviews: [titleLabel, previews])
        stack.isUserInteractionEnabled = false
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: LocalCollection.changed, object: nil)
        reload()
    }

    public required init?(coder: NSCoder) { fatalError() }

    public func setTextColor(_ color: UIColor) { titleLabel.textColor = color }

    @objc private func reload() {
        previews.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let items = (try? LocalCollection.load(account))?.gifts ?? []
        titleLabel.text = items.isEmpty ? "Создать локальный NFT  ＋" : "Локальные NFT · \(items.count)  ›"
        accessibilityLabel = titleLabel.text
        for gift in items.prefix(3) {
            let view = UIImageView(image: gift.image())
            view.widthAnchor.constraint(equalToConstant: 34).isActive = true
            view.heightAnchor.constraint(equalToConstant: 34).isActive = true
            previews.addArrangedSubview(view)
        }
    }

    public func open(from controller: UIViewController) {
        controller.present(UINavigationController(rootViewController: FgramNFTGallery(account: account)), animated: true)
    }
}

/// A device-local visual copy. No invoice, transfer or Telegram profile update.
public enum FgramGiftImport {
    private enum Destination { case collection, pin, background }

    private static func artwork(_ frame: UIImage) -> Data? {
        let longest = max(frame.size.width, frame.size.height)
        guard longest > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = 256 / longest
        let width = frame.size.width * scale
        let height = frame.size.height * scale
        return UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).pngData { _ in
            frame.draw(in: CGRect(x: (256 - width) / 2, y: (256 - height) / 2, width: width, height: height))
        }
    }

    public static func present(from controller: UIViewController, account: Int64, sourceId: Int64, name: String, number: Int, frame: UIImage?, inner: UInt32?, outer: UInt32?) {
        let title = "\(name) #\(number)"
        func notify(_ message: String) {
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            controller.present(alert, animated: true)
        }

        let existing: LocalGift?
        do {
            existing = try LocalCollection.load(account).gifts.first(where: { $0.telegramGiftId == sourceId })
        } catch {
            notify("Не удалось открыть локальную коллекцию.")
            return
        }
        let image = existing?.artwork ?? frame.flatMap { artwork($0) }
        guard let image else {
            notify("Модель ещё не загрузилась. Дождись появления подарка и повтори попытку.")
            return
        }

        let message = existing == nil
            ? "Сохрани статичную копию для своего профиля на этом устройстве. Покупки и списания звёзд не будет."
            : "Копия уже в твоей локальной коллекции. Изменения видны только на этом устройстве."
        let menu = UIAlertController(title: title, message: message, preferredStyle: .alert)

        func add(_ label: String, _ destination: Destination) {
            menu.addAction(UIAlertAction(title: label, style: .default) { _ in
                do {
                    var collection = try LocalCollection.load(account)
                    let gift: LocalGift
                    if let saved = collection.gifts.first(where: { $0.telegramGiftId == sourceId }) {
                        gift = saved
                    } else {
                        gift = LocalGift(id: UUID(), name: name, symbol: "🎁", number: number, color: 0, artwork: image, telegramGiftId: sourceId, innerRGB: inner, outerRGB: outer)
                        collection.gifts.insert(gift, at: 0)
                    }
                    let confirmation: String
                    switch destination {
                    case .collection:
                        confirmation = "Копия сохранена в разделе «Локальные NFT»."
                    case .pin:
                        collection.pins.removeAll { $0 == gift.id }
                        if collection.pins.count < 3 {
                            collection.pins.insert(gift.id, at: 0)
                            confirmation = "Копия закреплена в твоём профиле на этом устройстве."
                        } else {
                            confirmation = "Копия в коллекции. Для закрепления сначала открепи один из трёх подарков."
                        }
                    case .background:
                        collection.background = gift.id
                        confirmation = "Фон профиля изменён на этом устройстве."
                    }
                    try collection.save(account)
                    notify(confirmation)
                } catch {
                    notify("Не удалось сохранить копию. Проверь свободное место на устройстве.")
                }
            })
        }
        if existing == nil { add("Сохранить в коллекцию", .collection) }
        add("Закрепить в профиле", .pin)
        add("Поставить на фон", .background)
        menu.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        controller.present(menu, animated: true)
    }
}
