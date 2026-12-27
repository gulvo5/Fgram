import FgramCore
import UIKit

public struct FgramMonochromePalette: Sendable {
    public let isDark: Bool
    public let background: UIColor
    public let cardSurface: UIColor
    public let cardHighlightSurface: UIColor
    public let hairlineBorder: UIColor
    public let primaryText: UIColor
    public let secondaryText: UIColor
    public let accent: UIColor
    public let accentForeground: UIColor
    public let watermarkTint: UIColor

    public static let light = FgramMonochromePalette(
        isDark: false,
        background: UIColor(red: 0.965, green: 0.965, blue: 0.969, alpha: 1.0),
        cardSurface: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        cardHighlightSurface: UIColor(red: 0.933, green: 0.933, blue: 0.945, alpha: 1.0),
        hairlineBorder: UIColor(white: 0.04, alpha: 0.08),
        primaryText: UIColor(red: 0.039, green: 0.039, blue: 0.047, alpha: 1.0),
        secondaryText: UIColor(red: 0.424, green: 0.424, blue: 0.447, alpha: 1.0),
        accent: UIColor(red: 0.039, green: 0.039, blue: 0.047, alpha: 1.0),
        accentForeground: UIColor(white: 1.0, alpha: 1.0),
        watermarkTint: UIColor(white: 0.0, alpha: 0.045)
    )

    public static let darkAmoled = FgramMonochromePalette(
        isDark: true,
        background: UIColor(white: 0.0, alpha: 1.0),
        cardSurface: UIColor(red: 0.067, green: 0.067, blue: 0.075, alpha: 1.0),
        cardHighlightSurface: UIColor(red: 0.11, green: 0.11, blue: 0.122, alpha: 1.0),
        hairlineBorder: UIColor(white: 1.0, alpha: 0.09),
        primaryText: UIColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 1.0),
        secondaryText: UIColor(red: 0.557, green: 0.557, blue: 0.576, alpha: 1.0),
        accent: UIColor(white: 1.0, alpha: 1.0),
        accentForeground: UIColor(white: 0.0, alpha: 1.0),
        watermarkTint: UIColor(white: 1.0, alpha: 0.05)
    )

    public static func resolve(style: FgramThemeStyle, interfaceStyle: UIUserInterfaceStyle) -> FgramMonochromePalette {
        switch style {
        case .monochromeLight:
            return .light
        case .monochromeAmoled:
            return .darkAmoled
        case .monochromeSystem:
            return interfaceStyle == .dark ? .darkAmoled : .light
        }
    }
}
