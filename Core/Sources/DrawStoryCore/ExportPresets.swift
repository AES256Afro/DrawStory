import Foundation

/// How sharp the picture is for its size: how many bits a second it may use.
public enum ExportQuality: String, Codable, CaseIterable, Sendable {
    case high, medium, low

    public var label: String {
        switch self {
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }

    /// The most bits a second for a picture of `width` x `height`. High is the same at every size, as it was before
    /// there was a choice. Medium and low are set for 1920 x 1080 and a smaller picture gets its share.
    public func bitrate(width: Int, height: Int) -> Int {
        let share = min(1, Double(width * height) / Double(1920 * 1080))
        switch self {
        case .high: return VideoExporter.fullBitrate
        case .medium: return max(300_000, Int(3_000_000 * share))
        case .low: return max(200_000, Int(1_500_000 * share))
        }
    }
}

/// What a video is made like for one place it goes: how large the picture is, how sharp, and how big the file may be.
public struct ExportPreset: Codable, Equatable, Sendable {
    /// The most pixels along the picture's longer side, or nil for the size the project is drawn at.
    public var longSide: Int?
    public var quality: ExportQuality
    /// The most megabytes the file may have (a million bytes each), or nil for no limit.
    public var megabytes: Int?

    public init(longSide: Int? = nil, quality: ExportQuality = .high, megabytes: Int? = nil) {
        self.longSide = longSide
        self.quality = quality
        self.megabytes = megabytes
    }

    public var maxBytes: Int? {
        megabytes.map { $0 * 1_000_000 }
    }

    /// The picture's size for a video that is `full` at its own size: the same shape, never larger, both sides even.
    public func size(for full: (width: Int, height: Int)) -> (width: Int, height: Int) {
        VideoExporter.fitted(full, longSide: longSide)
    }

    /// The long sides and size limits a person picks from.
    public static let longSides: [Int?] = [nil, 1280, 960, 640]
    public static let limits: [Int?] = [nil, 8, 10, 20, 50, 100]
}

/// A place a video is made for.
public enum ExportTarget: String, Codable, CaseIterable, Sendable {
    case files, youtube, discord, bluesky, x

    public var label: String {
        switch self {
        case .files: return "Files"
        case .youtube: return "YouTube"
        case .discord: return "Discord"
        case .bluesky: return "Bluesky"
        case .x: return "X"
        }
    }

    /// What a video for this place is made like until the person changes it.
    public var usual: ExportPreset {
        switch self {
        // The file to keep, and YouTube, which makes its own smaller versions: everything as drawn.
        case .files, .youtube: return ExportPreset()
        // A chat channel: a small file that plays at once and does not fill the channel.
        case .discord: return ExportPreset(longSide: 1280, quality: .medium, megabytes: 8)
        // A feed on a phone: sharp at a phone's size, and not a file a service might refuse.
        case .bluesky, .x: return ExportPreset(longSide: 1280, quality: .high, megabytes: 50)
        }
    }
}
