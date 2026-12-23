import Foundation

/// A color an ink can have: red, green, blue and how solid it is, each from 0 to 1. Kept with a project so the
/// colors picked for it come back with it.
public struct InkColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    /// 1 is solid, 0.5 lets half of what is under it show through.
    public var alpha: Double

    /// The most colors a project keeps. The oldest goes when one more is picked.
    public static let most = 8

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        self.red = unit(red)
        self.green = unit(green)
        self.blue = unit(blue)
        // An ink that cannot be seen at all is no ink.
        self.alpha = max(unit(alpha), 0.05)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(red: try c.decode(Double.self, forKey: .red), green: try c.decode(Double.self, forKey: .green),
                  blue: try c.decode(Double.self, forKey: .blue), alpha: try c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1)
    }

    /// True when two colors look the same: each part within a 255th of the other's.
    public func matches(_ other: InkColor) -> Bool {
        abs(red - other.red) < 0.004 && abs(green - other.green) < 0.004 && abs(blue - other.blue) < 0.004 && abs(alpha - other.alpha) < 0.004
    }

    /// "#1D4ED8" for a solid color, with two more digits for one that is see-through: "#1D4ED880".
    public var hex: String {
        func part(_ value: Double) -> String { String(format: "%02X", Int((value * 255).rounded())) }
        return "#" + part(red) + part(green) + part(blue) + (alpha < 0.998 ? part(alpha) : "")
    }

    /// `colors` with `color` put first: a color already in the list moves to the front and is not kept twice,
    /// and the list never grows past `most`.
    public static func remembering(_ color: InkColor, in colors: [InkColor]) -> [InkColor] {
        Array(([color] + colors.filter { !$0.matches(color) }).prefix(most))
    }
}
