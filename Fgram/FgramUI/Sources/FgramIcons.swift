import UIKit

public enum FgramIcons {
    public static func settingsRowIcon() -> UIImage {
        let size = CGSize(width: 29.0, height: 29.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 7.0)
            UIColor(white: 0.08, alpha: 1.0).setFill()
            path.fill()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18.0, weight: .black),
                .foregroundColor: UIColor.white,
            ]
            let text = "F" as NSString
            let textSize = text.size(withAttributes: attrs)
            let origin = CGPoint(
                x: (size.width - textSize.width) * 0.5,
                y: (size.height - textSize.height) * 0.5
            )
            text.draw(at: origin, withAttributes: attrs)
        }.withRenderingMode(.alwaysOriginal)
    }

    public static func monochromeTemplateIcon() -> UIImage {
        let size = CGSize(width: 28.0, height: 28.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20.0, weight: .heavy),
                .foregroundColor: UIColor.white,
            ]
            let text = "F" as NSString
            let textSize = text.size(withAttributes: attrs)
            let origin = CGPoint(
                x: (size.width - textSize.width) * 0.5,
                y: (size.height - textSize.height) * 0.5
            )
            text.draw(at: origin, withAttributes: attrs)
        }.withRenderingMode(.alwaysTemplate)
    }
}
