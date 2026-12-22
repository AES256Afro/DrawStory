import SwiftUI

enum Theme {
    static let ink = Color(red: 0x1B / 255, green: 0x1F / 255, blue: 0x24 / 255)
    static let mute = Color(red: 0x5B / 255, green: 0x64 / 255, blue: 0x70 / 255)
    static let line = Color(red: 0xD5 / 255, green: 0xD9 / 255, blue: 0xDE / 255)
    static let lineStrong = Color(red: 0xB8 / 255, green: 0xBE / 255, blue: 0xC6 / 255)
    static let ground = Color(red: 0xEE / 255, green: 0xF0 / 255, blue: 0xF2 / 255)
    static let accent = Color(red: 0xB8 / 255, green: 0x40 / 255, blue: 0x0C / 255)
}

/// Flat rectangle button with a 4 pt corner. The system's rounded and glass button styles are not used anywhere in the app.
struct FlatButtonStyle: ButtonStyle {
    enum Kind { case plain, dark, accent }

    var kind: Kind = .plain
    var height: CGFloat = 44
    var fontSize: CGFloat = 14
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
            .font(.system(size: fontSize, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: fill ? .infinity : nil, minHeight: height)
            .foregroundStyle(kind == .plain ? Theme.ink : Color.white)
            .background(background)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(kind == .plain ? Theme.lineStrong : Color.clear, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Rectangle())
    }

    private var background: Color {
        switch kind {
        case .plain: return .white
        case .dark: return Theme.ink
        case .accent: return Theme.accent
        }
    }
}

struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.mute)
    }
}
