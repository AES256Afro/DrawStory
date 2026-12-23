import DrawStoryCore
import Foundation
import PencilKit
import UIKit

/// One layer of a frame, which can be hidden without being lost. A line layer holds strokes; a paint layer holds
/// pixels and no strokes.
struct FrameLayer: Identifiable {
    var id = UUID()
    var drawing = PKDrawing()
    /// The layer's pixels when it is a paint layer. The surface is shared by everyone who holds this layer, so a
    /// copy that is to be changed on its own needs `paint?.copy()`.
    var paint: PaintSurface?
    var hidden = false

    var isPaint: Bool { paint != nil }

    /// True when nothing is drawn or painted on the layer.
    var isEmpty: Bool {
        paint.map(\.isBlank) ?? drawing.strokes.isEmpty
    }

    /// The same layer under a new id, with pixels of its own.
    func copied() -> FrameLayer {
        FrameLayer(drawing: PKDrawing(strokes: drawing.strokes), paint: paint?.copy(), hidden: hidden)
    }
}

/// A frame's layers, bottom first, as they are kept in the frame's `.drawing` file.
///
/// A frame with one line layer is written as plain PencilKit data, exactly as before layers existed, so those files
/// stay readable by every version and by anything else that reads PencilKit. A frame with more than one layer, or
/// with a paint layer, is written as the JSON below; a paint layer's pixels are in it as a PNG. Everything that
/// copies or moves a frame (duplicate, history, trash, backup, sync) works on the file and so carries the layers
/// without knowing about them.
struct FrameLayers {
    static let most = 4

    var layers: [FrameLayer]
    /// Position of the layer that is on the canvas.
    var active: Int

    init(layers: [FrameLayer] = [FrameLayer()], active: Int = 0) {
        self.layers = layers.isEmpty ? [FrameLayer()] : layers
        self.active = min(max(active, 0), self.layers.count - 1)
    }

    private struct File: Codable {
        struct Layer: Codable {
            var id: UUID
            var hidden: Bool
            var drawing: Data
            /// A paint layer's pixels as a PNG. Missing on a line layer and in files written before 0.13.0.
            var paint: Data?
        }

        var drawStoryLayers: Int
        var active: Int
        var layers: [Layer]
    }

    /// nil when the data is neither PencilKit data nor a layers file.
    init?(data: Data) {
        // PencilKit's own data is binary and never starts with a brace.
        if data.first == UInt8(ascii: "{") {
            guard let file = try? JSONDecoder().decode(File.self, from: data), !file.layers.isEmpty else { return nil }
            var read: [FrameLayer] = []
            for layer in file.layers {
                if let png = layer.paint {
                    guard let surface = PaintSurface(png: png) else { return nil }
                    read.append(FrameLayer(id: layer.id, paint: surface, hidden: layer.hidden))
                    continue
                }
                guard let drawing = try? PKDrawing(data: layer.drawing) else { return nil }
                // A drawing is never shown with the identity it was read with: see `EditorModel.fresh`.
                read.append(FrameLayer(id: layer.id, drawing: PKDrawing(strokes: drawing.strokes), hidden: layer.hidden))
            }
            self.init(layers: read, active: file.active)
        } else {
            guard let drawing = try? PKDrawing(data: data) else { return nil }
            self.init(layers: [FrameLayer(drawing: PKDrawing(strokes: drawing.strokes))])
        }
    }

    func data() throws -> Data {
        if layers.count == 1, !layers[0].isPaint {
            return layers[0].drawing.dataRepresentation()
        }
        let file = File(drawStoryLayers: 1, active: active, layers: layers.map {
            File.Layer(id: $0.id, hidden: $0.hidden, drawing: $0.isPaint ? Data() : $0.drawing.dataRepresentation(), paint: $0.paint?.pngData())
        })
        return try JSONEncoder().encode(file)
    }

    var isEmpty: Bool {
        layers.allSatisfy(\.isEmpty)
    }

    var hasPaint: Bool {
        layers.contains(where: \.isPaint)
    }

    /// The strokes of the line layers that show, bottom first, as one drawing. Paint is not in it.
    var visibleStrokes: PKDrawing {
        Self.merged(layers.filter { !$0.hidden })
    }

    /// The strokes of line layers as one drawing. Paint layers add nothing to it.
    static func merged(_ layers: [FrameLayer]) -> PKDrawing {
        PKDrawing(strokes: layers.flatMap { $0.drawing.strokes })
    }

    /// The layers that show, bottom first, as one picture the size of the page. This is the frame's picture: the
    /// video, the GIF and the small pictures use it. nil when nothing shows.
    static func picture(of layers: [FrameLayer], size: CGSize) -> UIImage? {
        let shown = layers.filter { !$0.hidden && !$0.isEmpty }
        guard !shown.isEmpty else { return nil }
        let rect = CGRect(origin: .zero, size: size)
        var picture: UIImage?
        // PencilKit swaps dark and light ink in dark mode. Pictures are always rendered for a white page.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            if !shown.contains(where: \.isPaint) {
                picture = merged(shown).image(from: rect, scale: 1)
                return
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                // Line layers that lie next to each other are drawn as one drawing, as they always were.
                var lines: [FrameLayer] = []
                func drawLines() {
                    guard !lines.isEmpty else { return }
                    merged(lines).image(from: rect, scale: 1).draw(in: rect)
                    lines = []
                }
                for layer in shown {
                    if let paint = layer.paint {
                        drawLines()
                        if let image = paint.makeImage() {
                            UIImage(cgImage: image).draw(in: rect)
                        }
                    } else {
                        lines.append(layer)
                    }
                }
                drawLines()
            }
        }
        return picture
    }

    /// Two layers that lie on each other as one. Two line layers stay lines. With paint in either, the result is
    /// paint: strokes cannot take pixels in, but pixels can take a picture of strokes.
    static func joined(lower: FrameLayer, upper: FrameLayer, size: CGSize) -> FrameLayer {
        if !lower.isPaint, !upper.isPaint {
            return FrameLayer(id: lower.id, drawing: merged([lower, upper]), hidden: false)
        }
        let surface = PaintSurface(width: Int(size.width), height: Int(size.height))
        var both = [lower, upper]
        both[0].hidden = false
        both[1].hidden = false
        if let image = picture(of: both, size: size)?.cgImage {
            surface.draw(image)
        }
        return FrameLayer(id: lower.id, paint: surface, hidden: false)
    }
}
