import CoreText
import SwiftUI
import UIKit

/// The colors of branding direction 2, "Talking panel": yellow on a near-black, on warm paper gray.
enum Theme {
    static let ink = Color(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255)
    static let mute = Color(red: 0x4D / 255, green: 0x50 / 255, blue: 0x58 / 255)
    static let line = Color(red: 0xDA / 255, green: 0xDA / 255, blue: 0xD3 / 255)
    static let lineStrong = Color(red: 0xBD / 255, green: 0xBD / 255, blue: 0xB4 / 255)
    /// The frames before the open one show faintly in this color and the frame after in the other, so the two
    /// are told apart from each other and from the ink of the open frame.
    static let onionBefore = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
    static let onionAfter = Color(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255)
    static let ground = Color(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF1 / 255)
    /// The yellow. Only ever a fill: on white its contrast is under 2 to 1, too faint for text or a thin outline.
    static let accent = Color(red: 0xF2 / 255, green: 0xB7 / 255, blue: 0x05 / 255)
    /// Text on an accent fill.
    static let onAccent = ink
    /// Warnings, and overlays drawn on a white page (the pan and zoom frames, the chosen cut-out).
    /// A dark amber that reads on white, where the yellow does not.
    static let attention = Color(red: 0x7A / 255, green: 0x56 / 255, blue: 0x00 / 255)
}

/// The app's typeface, Space Grotesk (SIL Open Font License, the license text is bundled beside the font file).
enum BrandFont {
    /// Makes the bundled font known to the system. Called once when the app starts.
    static func register() {
        guard let url = Bundle.main.url(forResource: "SpaceGrotesk", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    /// How much larger than its set size the type may become when the iPad's text size is turned up. The screens
    /// are laid out in fixed columns, which hold up to this and not beyond.
    static let largest: CGFloat = 1.2

    /// A size that follows the iPad's text size setting: never smaller than set, and at most `largest` times it.
    static func scaled(_ size: CGFloat) -> CGFloat {
        min(max(UIFontMetrics.default.scaledValue(for: size), size), (size * largest).rounded())
    }

    /// One file holds every weight from 300 to 700, so the weight is set on the font's weight axis and not by
    /// asking for a differently named font.
    static func uiFont(_ size: CGFloat, _ weight: Font.Weight) -> UIFont {
        let value: CGFloat
        switch weight {
        case .ultraLight, .thin, .light: value = 300
        case .medium: value = 500
        case .semibold: value = 600
        case .bold, .heavy, .black: value = 700
        default: value = 400
        }
        // 0x77676874 is the four letters "wght", the name of the weight axis.
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Space Grotesk",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [0x77676874: value]
        ])
        return UIFont(descriptor: descriptor, size: size)
    }
}

extension Font {
    /// The brand typeface at `size` points, a little larger when the iPad's text size is turned up (`BrandFont.scaled`).
    static func brand(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font(BrandFont.uiFont(BrandFont.scaled(size), weight))
    }
}

/// Flat rectangle button with a 4 pt corner. The system's rounded and glass button styles are not used anywhere in the app.
struct FlatButtonStyle: ButtonStyle {
    enum Kind { case plain, dark, accent }

    var kind: Kind = .plain
    var height: CGFloat = 44
    var fontSize: CGFloat = 15
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        FlatButtonBody(configuration: configuration, kind: kind, height: height, fontSize: fontSize, fill: fill)
    }
}

private struct FlatButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: FlatButtonStyle.Kind
    let height: CGFloat
    let fontSize: CGFloat
    let fill: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.brand(fontSize, .semibold))
            .lineLimit(1)
            // A label a few points too wide gets a little smaller before it is cut off with dots.
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 12)
            .frame(maxWidth: fill ? .infinity : nil, minHeight: height)
            .foregroundStyle(foreground)
            .background(background)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(kind == .plain ? Theme.lineStrong : Color.clear, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch kind {
        case .plain: return Theme.ink
        case .dark: return .white
        case .accent: return Theme.onAccent
        }
    }

    private var background: Color {
        switch kind {
        case .plain: return .white
        case .dark: return Theme.ink
        case .accent: return Theme.accent
        }
    }
}

/// How loud the microphone is while a take runs, so a silent or clipping microphone shows before the take is wasted.
struct LevelMeter: View {
    var level: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Theme.line
                (level > 0.94 ? Theme.attention : Theme.ink)
                    .frame(width: geo.size.width * min(max(level, 0), 1))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int((level * 100).rounded())) percent")
    }
}

struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(.brand(13, .bold))
            .foregroundStyle(Theme.mute)
    }
}
