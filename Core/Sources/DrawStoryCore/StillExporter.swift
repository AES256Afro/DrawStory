import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum StillError: Error, LocalizedError, Equatable {
    /// `index` is the position that was asked for, counted from 0. `count` is how many panels the project has.
    case noSuchPanel(index: Int, count: Int)
    /// `index` is the position that was asked for, counted from 0. `count` is how many frames the panel has.
    case noSuchFrame(index: Int, count: Int)
    case cannotEncode

    public var errorDescription: String? {
        switch self {
        case .noSuchPanel(_, 0): return "The project has no panels, so there is no picture to save. Add a panel first."
        case .noSuchPanel(let index, let count): return "There is no panel number \(index + 1). The last one is number \(count). Pick a panel and try again."
        case .noSuchFrame(let index, let count): return "There is no frame number \(index + 1) on this panel. The last one is number \(count). Pick a frame and try again."
        case .cannotEncode: return "The picture could not be turned into a PNG file. Try again, and restart the app if it keeps happening."
        }
    }
}

/// Saves one frame of a panel as a picture, the way the video shows it when the panel starts.
public enum StillExporter {
    /// The frame's photo (unless it is only a guide), its drawing, the panel's cut-outs at their starting places and
    /// its bubbles, at the project's full size and without pan or zoom. `panel` is a position in `project.panels` and `frame` a
    /// position in that panel's `frames`, both counted from 0. With `caption` on, the panel's text is drawn over the
    /// bottom as in a video with captions; the project's own `showCaptions` is not looked at.
    public static func image(project: StoryProject, store: ProjectStore, panel: Int, frame: Int, caption: Bool) throws -> CGImage {
        guard project.panels.indices.contains(panel) else {
            throw StillError.noSuchPanel(index: panel, count: project.panels.count)
        }
        let shown = project.panels[panel]
        guard shown.frames.indices.contains(frame) else {
            throw StillError.noSuchFrame(index: frame, count: shown.frames.count)
        }
        let pictures = FramePainter.pictures(of: shown.frames[frame], project: project.id, store: store)
        let cutouts = FramePainter.placed(shown.cutouts, images: FramePainter.cutoutImages(of: shown, project: project.id, store: store), at: 0)
        let text = caption ? shown.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let buffer = try FramePainter.frame(drawing: pictures.drawing, photo: pictures.photo, cutouts: cutouts, bubbles: shown.bubbles, caption: text, layout: FramePainter.Layout(width: project.width, height: project.height))
        guard let picture = FramePainter.picture(from: buffer) else { throw ExportError.cannotCreateFrame }
        return picture
    }

    /// Writes that picture as a PNG. A file already at `url` is replaced.
    public static func export(project: StoryProject, store: ProjectStore, panel: Int, frame: Int, caption: Bool, to url: URL) throws {
        let picture = try image(project: project, store: store, panel: panel, frame: frame, caption: caption)
        // The PNG is built in memory and written in one step, so a failure never leaves half a file at `url`.
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw StillError.cannotEncode
        }
        CGImageDestinationAddImage(destination, picture, nil)
        guard CGImageDestinationFinalize(destination) else { throw StillError.cannotEncode }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
