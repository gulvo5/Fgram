import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

// The wallet card comes from Telegram's profile data. Never look up or persist addresses.
public final class FgramWalletRing: UIImageView {
    private var renderedAddress = ""

    public func update(in host: UIView, avatar: CGRect, address: String?, visibility: CGFloat) {
        guard let address, !address.isEmpty, address.utf8.count <= 80, avatar.width >= 64, visibility > 0.01 else {
            self.layer.removeAnimation(forKey: "gramOrbit")
            self.removeFromSuperview()
            return
        }
        if self.superview !== host {
            self.isUserInteractionEnabled = false
            host.addSubview(self)
        }
        let side = avatar.width + 22
        self.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        self.center = CGPoint(x: avatar.midX, y: avatar.midY)
        self.alpha = min(1, visibility)
        if self.renderedAddress != address {
            self.renderedAddress = address
            let letters = Array(address + " • ")
            self.image = UIGraphicsImageRenderer(size: CGSize(width: 144, height: 144)).image { output in
                let ctx = output.cgContext
                ctx.translateBy(x: 72, y: 72)
                ctx.setStrokeColor(UIColor(white: 0.06, alpha: 0.68).cgColor)
                ctx.setLineWidth(11)
                ctx.strokeEllipse(in: CGRect(x: -65, y: -65, width: 130, height: 130))
                let font = UIFont.monospacedSystemFont(ofSize: min(9, 580 / CGFloat(letters.count)), weight: .semibold)
                let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
                for letter in letters {
                    let glyph = String(letter) as NSString
                    let size = glyph.size(withAttributes: style)
                    glyph.draw(at: CGPoint(x: -size.width / 2, y: -65 - size.height / 2), withAttributes: style)
                    ctx.rotate(by: 2 * CGFloat.pi / CGFloat(letters.count))
                }
            }
        }
        if UIAccessibility.isReduceMotionEnabled {
            self.layer.removeAnimation(forKey: "gramOrbit")
        } else if self.layer.animation(forKey: "gramOrbit") == nil {
            let orbit = CABasicAnimation(keyPath: "transform.rotation.z")
            orbit.byValue = 2 * Double.pi
            orbit.duration = 24
            orbit.repeatCount = .infinity
            orbit.timingFunction = CAMediaTimingFunction(name: .linear)
            self.layer.add(orbit, forKey: "gramOrbit")
        }
    }
}

public final class FgramProfileVideo: UIView {
    private static let changed = Notification.Name("FgramProfileVideoChanged")
    private static func key(_ account: Int64) -> String { "fgram.profile.video.\(account)" }
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FgramVideo", isDirectory: true)
    }
    private static func url(_ account: Int64) -> URL? {
        guard let name = UserDefaults.standard.string(forKey: key(account)), name == (name as NSString).lastPathComponent else { return nil }
        let file = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }
    public static func hasVideo(_ account: Int64) -> Bool { url(account) != nil }

    static func replace(_ account: Int64, with file: URL?) {
        let old = url(account)
        UserDefaults.standard.set(file?.lastPathComponent, forKey: key(account))
        NotificationCenter.default.post(name: changed, object: nil)
        if let old, old != file { try? FileManager.default.removeItem(at: old) }
    }

    static func save(_ source: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
        try fm.copyItem(at: source, to: file)
        return file
    }

    private let movie = AVPlayerLayer()
    private let fade = CAGradientLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var account: Int64?
    private var file: URL?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        self.movie.videoGravity = .resizeAspectFill
        self.layer.addSublayer(self.movie)
        self.movie.opacity = 0.65
        self.fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        self.fade.locations = [0, 0.5, 1]
        self.layer.mask = self.fade
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(self.reloadVideo), name: Self.changed, object: nil)
        center.addObserver(self, selector: #selector(self.pauseVideo), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(self.syncPlayback), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(self.syncPlayback), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.movie.frame = self.bounds
        self.fade.frame = self.bounds
        CATransaction.commit()
    }

    public func update(in host: UIView, above anchor: UIView, account: Int64?, frame: CGRect, visibility: CGFloat) {
        if self.account != account {
            self.account = account
            self.reloadVideo()
        }
        guard account != nil else { self.removeFromSuperview(); return }
        if self.superview !== host {
            guard anchor.superview === host else { return }
            host.insertSubview(self, aboveSubview: anchor)
        }
        self.frame = frame
        let wasVisible = self.alpha > 0.01
        self.alpha = max(0, min(1, visibility))
        if wasVisible != (self.alpha > 0.01) { self.syncPlayback() }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        self.syncPlayback()
    }

    @objc private func pauseVideo() { self.player?.pause() }

    @objc private func reloadVideo() {
        let next = self.account.flatMap { Self.url($0) }
        guard next != self.file else { return }
        self.pauseVideo()
        self.looper?.disableLooping()
        self.looper = nil
        self.movie.player = nil
        self.player = nil
        self.file = next
        self.syncPlayback()
    }

    @objc private func syncPlayback() {
        guard let file = self.file, self.window != nil, self.alpha > 0.01,
              UIApplication.shared.applicationState == .active else { self.pauseVideo(); return }
        if self.player == nil {
            let queue = AVQueuePlayer()
            queue.isMuted = true
            queue.allowsExternalPlayback = false
            self.looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: file))
            self.player = queue
            self.movie.player = queue
        }
        if UIAccessibility.isReduceMotionEnabled { self.pauseVideo() } else { self.player?.play() }
    }
}

@available(iOS 14.0, *)
extension FgramSettingsController: PHPickerViewControllerDelegate {
    func showVideoOptions() {
        let alert = UIAlertController(title: "Видеофон профиля", message: "Только на этом устройстве. Видео повторяется без звука за круглым аватаром.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Выбрать видео", style: .default) { [weak self] _ in
            guard let self else { return }
            var config = PHPickerConfiguration()
            config.filter = .videos
            config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        if FgramProfileVideo.hasVideo(self.localAccount) {
            alert.addAction(UIAlertAction(title: "Удалить фон", style: .destructive) { [weak self] _ in
                guard let self else { return }
                self.videoRequest = nil
                FgramProfileVideo.replace(self.localAccount, with: nil)
            })
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        self.present(alert, animated: true)
    }

    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        let account = self.localAccount
        let request = UUID()
        self.videoRequest = request
        _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] source, _ in
            let file = source.flatMap { try? FgramProfileVideo.save($0) }
            DispatchQueue.main.async {
                guard let self, self.videoRequest == request else {
                    if let file { try? FileManager.default.removeItem(at: file) }
                    return
                }
                let message: String
                if let file {
                    FgramProfileVideo.replace(account, with: file)
                    message = "Видеофон установлен"
                } else {
                    message = "Не удалось загрузить видео"
                }
                let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "ОК", style: .default))
                self.present(alert, animated: true)
            }
        }
    }
}
