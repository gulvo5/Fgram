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

    /// Default unified #969696 neutral grey theme with pure white buttons and crisp high-contrast labels.
    public static let neutralGrey = FgramMonochromePalette(
        isDark: true,
        background: UIColor(red: 150.0 / 255.0, green: 150.0 / 255.0, blue: 150.0 / 255.0, alpha: 1.0),
        cardSurface: UIColor(red: 120.0 / 255.0, green: 120.0 / 255.0, blue: 122.0 / 255.0, alpha: 1.0),
        cardHighlightSurface: UIColor(red: 102.0 / 255.0, green: 102.0 / 255.0, blue: 105.0 / 255.0, alpha: 1.0),
        hairlineBorder: UIColor(white: 1.0, alpha: 0.22),
        primaryText: UIColor(white: 1.0, alpha: 1.0),
        secondaryText: UIColor(white: 0.92, alpha: 1.0),
        accent: UIColor(white: 1.0, alpha: 1.0),
        accentForeground: UIColor(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 22.0 / 255.0, alpha: 1.0),
        watermarkTint: UIColor(white: 1.0, alpha: 0.08)
    )

    public static let light = FgramMonochromePalette(
        isDark: false,
        background: UIColor(red: 0.955, green: 0.955, blue: 0.96, alpha: 1.0),
        cardSurface: UIColor(red: 0.88, green: 0.88, blue: 0.89, alpha: 1.0),
        cardHighlightSurface: UIColor(red: 0.81, green: 0.81, blue: 0.83, alpha: 1.0),
        hairlineBorder: UIColor(white: 0.04, alpha: 0.10),
        primaryText: UIColor(red: 0.039, green: 0.039, blue: 0.047, alpha: 1.0),
        secondaryText: UIColor(red: 0.35, green: 0.35, blue: 0.38, alpha: 1.0),
        accent: UIColor(white: 1.0, alpha: 1.0),
        accentForeground: UIColor(red: 0.039, green: 0.039, blue: 0.047, alpha: 1.0),
        watermarkTint: UIColor(white: 0.0, alpha: 0.05)
    )

    public static let darkAmoled = FgramMonochromePalette(
        isDark: true,
        background: UIColor(white: 0.0, alpha: 1.0),
        cardSurface: UIColor(red: 0.085, green: 0.085, blue: 0.092, alpha: 1.0),
        cardHighlightSurface: UIColor(red: 0.135, green: 0.135, blue: 0.145, alpha: 1.0),
        hairlineBorder: UIColor(white: 1.0, alpha: 0.11),
        primaryText: UIColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1.0),
        secondaryText: UIColor(red: 0.65, green: 0.65, blue: 0.68, alpha: 1.0),
        accent: UIColor(white: 1.0, alpha: 1.0),
        accentForeground: UIColor(white: 0.0, alpha: 1.0),
        watermarkTint: UIColor(white: 1.0, alpha: 0.06)
    )

    public static func resolve(style: FgramThemeStyle, interfaceStyle: UIUserInterfaceStyle) -> FgramMonochromePalette {
        switch style {
        case .monochromeSystem:
            return .neutralGrey
        case .monochromeLight:
            return .light
        case .monochromeAmoled:
            return .darkAmoled
        }
    }
}
