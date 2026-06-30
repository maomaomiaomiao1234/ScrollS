import SwiftUI

enum AppColor {
    static let accent = Color(hex: "C95D3F")
    static let accentSoft = Color(light: "FFF0E9", dark: "3A241F")
    static let accentPressed = Color(hex: "A84730")
    static let background = Color(light: "FAF8F4", dark: "1C1B1A")
    static let surface = Color(light: "FFFFFF", dark: "2A2927")
    static let elevatedSurface = Color(light: "F4F0EA", dark: "34312E")
    static let textPrimary = Color(light: "1D1B18", dark: "F3F0EA")
    static let textSecondary = Color(light: "6F6860", dark: "AEA7A0")
    static let textTertiary = Color(light: "9C948A", dark: "7C756E")
    static let divider = Color(light: "E5DDD3", dark: "403B36")
    static let success = Color(light: "2F7D4A", dark: "69C58A")
    static let warning = Color(light: "9A5B12", dark: "E6A95F")
}

enum AppFont {
    static let display = Font.system(.largeTitle, design: .serif).weight(.bold)
    static let displaySmall = Font.system(.title2, design: .serif).weight(.bold)
    static let heading = Font.system(.title3, design: .default).weight(.semibold)
    static let subheading = Font.system(.headline, design: .default).weight(.medium)
    static let body = Font.system(.body, design: .default)
    static let bodySmall = Font.system(.subheadline, design: .default)
    static let caption = Font.system(.caption, design: .default)
    static let captionMedium = Font.system(.caption, design: .default).weight(.medium)
}

enum AppSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

enum AppRadius {
    static let s: CGFloat = 8
    static let m: CGFloat = 8
    static let l: CGFloat = 12
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    init(light lightHex: String, dark darkHex: String) {
        #if os(iOS)
        self.init(uiColor: UIColor(light: UIColor(Color(hex: lightHex)), dark: UIColor(Color(hex: darkHex))))
        #elseif os(macOS)
        self.init(nsColor: NSColor(light: NSColor(Color(hex: lightHex)), dark: NSColor(Color(hex: darkHex))))
        #else
        self.init(hex: lightHex)
        #endif
    }
}

#if os(iOS)
import UIKit

extension UIColor {
    convenience init(light: UIColor, dark: UIColor) {
        self.init { traitCollection in
            traitCollection.userInterfaceStyle == .dark ? dark : light
        }
    }
}
#elseif os(macOS)
import AppKit

extension NSColor {
    convenience init(light: NSColor, dark: NSColor) {
        self.init(name: nil) { appearance in
            let bestMatch = appearance.bestMatch(from: [.darkAqua, .aqua])
            return bestMatch == .darkAqua ? dark : light
        }
    }
}
#endif

struct Surface<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(AppSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}
