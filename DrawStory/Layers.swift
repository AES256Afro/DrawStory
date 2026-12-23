import Foundation
import PencilKit

/// One layer of a frame: its own strokes, which can be hidden without being lost.
struct FrameLayer: Identifiable {
    var id = UUID()
    var drawing = PKDrawing()
    var hidden = false
}

/// A frame's layers, bottom first, as they are kept in the frame's `.drawing` file.
///
/// A frame with one layer is written as plain PencilKit data, exactly as before layers existed, so those files stay
/// readable by every version and by anything else that reads PencilKit. Only a frame with more than one layer is
/// written as the JSON below. Everything that copies or moves a frame (duplicate, history, trash, backup, sync)
/// works on the file and so carries the layers without knowing about them.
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
        if layers.count == 1 {
            return layers[0].drawing.dataRepresentation()
        }
        let file = File(drawStoryLayers: 1, active: active, layers: layers.map {
            File.Layer(id: $0.id, hidden: $0.hidden, drawing: $0.drawing.dataRepresentation())
        })
        return try JSONEncoder().encode(file)
    }

    var isEmpty: Bool {
        layers.allSatisfy { $0.drawing.strokes.isEmpty }
    }

    /// The strokes of the layers that show, bottom first, as one drawing. This is the frame's picture.
    var visible: PKDrawing {
        Self.merged(layers.filter { !$0.hidden })
    }

    static func merged(_ layers: [FrameLayer]) -> PKDrawing {
        PKDrawing(strokes: layers.flatMap { $0.drawing.strokes })
    }
}
