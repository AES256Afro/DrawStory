import DrawStoryCore
import PencilKit
import UIKit

/// The stories the Start screen can make, each drawn here in code so the app ships no picture files for them.
enum SampleStory: String, CaseIterable, Identifiable {
    case talk, boat

    var id: String { rawValue }

    var name: String {
        switch self {
        case .talk: return "A talk on the hill"
        case .boat: return "A boat on the waves"
        }
    }

    var detail: String {
        switch self {
        case .talk: return "Two characters, five shots, bubbles with tails. In Script, \"Speak the panels without a voice\" lets you hear them."
        case .boat: return "Waves and a gull as actions, a boat that bobs, a word that jumps out."
        }
    }
}

/// Writes a sample story into the project store: its drawings as strokes, so every line can be changed.
@MainActor
struct SampleBuilder {
    let store: ProjectStore
    let library: LibraryStore
    private let page = CGSize(width: 1920, height: 1080)

    private let ink = UIColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
    private let red = UIColor(red: 0.80, green: 0.16, blue: 0.16, alpha: 1)
    private let blue = UIColor(red: 0.12, green: 0.31, blue: 0.85, alpha: 1)
    private let green = UIColor(red: 0.12, green: 0.44, blue: 0.22, alpha: 1)
    private let yellow = UIColor(red: 0.87, green: 0.63, blue: 0.0, alpha: 1)
    private let brown = UIColor(red: 0.50, green: 0.30, blue: 0.14, alpha: 1)

    func make(_ sample: SampleStory) throws -> StoryProject {
        switch sample {
        case .talk: return try talk()
        case .boat: return try boat()
        }
    }

    // MARK: Strokes

    /// A line through `points`. PencilKit bends a path toward its points and not through them, so they are
    /// set every few units: the line then goes where it was meant to.
    private func line(_ points: [CGPoint], _ color: UIColor, width: CGFloat = 8) -> PKStroke {
        var dense: [CGPoint] = []
        for (from, to) in zip(points, points.dropFirst()) {
            let steps = max(1, Int(hypot(to.x - from.x, to.y - from.y) / 8))
            for step in 0..<steps {
                let share = CGFloat(step) / CGFloat(steps)
                dense.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
            }
        }
        if let last = points.last { dense.append(last) }
        var offset = 0.0
        let controls = dense.map { point -> PKStrokePoint in
            offset += 0.004
            return PKStrokePoint(location: point, timeOffset: offset, size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: controls, creationDate: Date()))
    }

    private func oval(_ center: CGPoint, _ radiusX: CGFloat, _ radiusY: CGFloat? = nil, _ color: UIColor, width: CGFloat = 8) -> PKStroke {
        let radiusY = radiusY ?? radiusX
        let points = (0...48).map { step -> CGPoint in
            let angle = CGFloat(step) / 48 * 2 * .pi
            return CGPoint(x: center.x + cos(angle) * radiusX, y: center.y + sin(angle) * radiusY)
        }
        return line(points, color, width: width)
    }

    /// A filled round spot: one short stroke as wide as the spot.
    private func spot(_ center: CGPoint, _ diameter: CGFloat, _ color: UIColor) -> PKStroke {
        line([CGPoint(x: center.x - 0.5, y: center.y), CGPoint(x: center.x + 0.5, y: center.y)], color, width: diameter)
    }

    private func box(_ rect: CGRect, _ color: UIColor, width: CGFloat = 8) -> PKStroke {
        line([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.minY)], color, width: width)
    }

    private func wave(from: CGFloat, to: CGFloat, y: CGFloat, height: CGFloat, length: CGFloat, shift: CGFloat, _ color: UIColor, width: CGFloat = 8) -> PKStroke {
        let points = stride(from: from, through: to, by: 12).map { x in
            CGPoint(x: x, y: y + sin((x / length + shift) * 2 * .pi) * height)
        }
        return line(points, color, width: width)
    }

    // MARK: Files

    private func picture(of strokes: [PKStroke], in rect: CGRect) -> Data? {
        var made: UIImage?
        // PencilKit turns dark inks light under a dark look. The pictures are for a white page.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            made = PKDrawing(strokes: strokes).image(from: rect, scale: 1)
        }
        return made?.pngData()
    }

    private func write(_ strokes: [PKStroke], frame: UUID, project: UUID) throws {
        try FileManager.default.createDirectory(at: store.panelsDirectory(project), withIntermediateDirectories: true)
        let layers = [FrameLayer(drawing: PKDrawing(strokes: strokes))]
        try FrameLayers(layers: layers).data().write(to: store.drawingURL(project: project, panel: frame), options: .atomic)
        try FrameLayers.picture(of: layers, size: page)?.pngData()?.write(to: store.imageURL(project: project, panel: frame), options: .atomic)
    }

    private func write(_ data: Data?, to url: URL) throws {
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    // MARK: A talk on the hill

    private enum Mouth { case shut, open }
    private enum Eyes { case open, shut }

    /// A figure in a box of 320 by 600 with its head at the top.
    private func figure(_ color: UIColor, cap: Bool, mouth: Mouth, eyes: Eyes) -> [PKStroke] {
        var strokes: [PKStroke] = []
        // The white spot keeps what is drawn behind the head from showing through it.
        strokes.append(spot(CGPoint(x: 160, y: 96), 130, .white))
        strokes.append(oval(CGPoint(x: 160, y: 96), 76, nil, ink, width: 9))
        switch eyes {
        case .open:
            strokes.append(spot(CGPoint(x: 133, y: 84), 16, ink))
            strokes.append(spot(CGPoint(x: 187, y: 84), 16, ink))
        case .shut:
            strokes.append(line([CGPoint(x: 120, y: 86), CGPoint(x: 146, y: 86)], ink, width: 7))
            strokes.append(line([CGPoint(x: 174, y: 86), CGPoint(x: 200, y: 86)], ink, width: 7))
        }
        switch mouth {
        case .shut:
            strokes.append(line([CGPoint(x: 134, y: 124), CGPoint(x: 147, y: 132), CGPoint(x: 160, y: 135), CGPoint(x: 173, y: 132), CGPoint(x: 186, y: 124)], ink, width: 7))
        case .open:
            strokes.append(spot(CGPoint(x: 160, y: 130), 38, ink))
        }
        if cap {
            strokes.append(line([CGPoint(x: 86, y: 62), CGPoint(x: 110, y: 30), CGPoint(x: 160, y: 16), CGPoint(x: 210, y: 30), CGPoint(x: 234, y: 62)], color, width: 14))
            strokes.append(line([CGPoint(x: 86, y: 62), CGPoint(x: 280, y: 62)], color, width: 14))
        } else {
            strokes.append(line([CGPoint(x: 92, y: 60), CGPoint(x: 62, y: 96), CGPoint(x: 50, y: 150)], color, width: 14))
            strokes.append(line([CGPoint(x: 228, y: 60), CGPoint(x: 258, y: 96), CGPoint(x: 270, y: 150)], color, width: 14))
        }
        strokes.append(line([CGPoint(x: 160, y: 174), CGPoint(x: 160, y: 390)], color, width: 14))
        strokes.append(line([CGPoint(x: 160, y: 230), CGPoint(x: 78, y: 320)], color, width: 12))
        strokes.append(line([CGPoint(x: 160, y: 230), CGPoint(x: 242, y: 320)], color, width: 12))
        strokes.append(line([CGPoint(x: 160, y: 390), CGPoint(x: 100, y: 580)], color, width: 12))
        strokes.append(line([CGPoint(x: 160, y: 390), CGPoint(x: 220, y: 580)], color, width: 12))
        return strokes
    }

    private func hill(at x: CGFloat) -> CGFloat {
        870 - 110 * sin(x / page.width * .pi)
    }

    private func place() -> [PKStroke] {
        var strokes: [PKStroke] = []
        strokes.append(line(stride(from: CGFloat(0), through: page.width, by: 24).map { CGPoint(x: $0, y: hill(at: $0)) }, green, width: 16))
        strokes.append(oval(CGPoint(x: 230, y: 190), 84, nil, yellow, width: 12))
        // The forest: a few trees on both sides.
        for x in [CGFloat(90), 330, 470, 1790] {
            let foot = hill(at: x)
            strokes.append(line([CGPoint(x: x, y: foot), CGPoint(x: x, y: foot - 170)], brown, width: 16))
            strokes.append(oval(CGPoint(x: x, y: foot - 240), 84, 92, green, width: 10))
        }
        // The house.
        let foot = hill(at: 1500) + 6
        let walls = CGRect(x: 1360, y: foot - 250, width: 290, height: 250)
        strokes.append(box(walls, ink))
        strokes.append(line([CGPoint(x: walls.minX - 30, y: walls.minY), CGPoint(x: walls.midX, y: walls.minY - 130), CGPoint(x: walls.maxX + 30, y: walls.minY), CGPoint(x: walls.minX - 30, y: walls.minY)], red, width: 10))
        strokes.append(box(CGRect(x: walls.minX + 40, y: walls.maxY - 130, width: 70, height: 130), brown))
        strokes.append(box(CGRect(x: walls.maxX - 120, y: walls.minY + 50, width: 70, height: 70), blue))
        return strokes
    }

    private func talk() throws -> StoryProject {
        let scene = StoryScene(title: "On the hill", hasBackground: true)
        // The id comes first: the pictures are written under it before the project that lists them exists.
        let id = UUID()
        var panels: [Panel] = []
        let body = CGRect(x: 0, y: 0, width: 320, height: 600)

        /// The character in the library's cast, added the first time the sample is made, so Script can name who
        /// speaks and the character can be put into other stories.
        func member(_ name: String, color: UIColor, cap: Bool) throws -> UUID {
            if let known = ScriptLines.member(named: name, in: library.load().cast) { return known.id }
            guard let usual = picture(of: figure(color, cap: cap, mouth: .shut, eyes: .open), in: body) else { throw CocoaError(.fileWriteUnknown) }
            return try library.addCast(name: name, picture: usual, open: picture(of: figure(color, cap: cap, mouth: .open, eyes: .open), in: body),
                                       shut: picture(of: figure(color, cap: cap, mouth: .shut, eyes: .shut), in: body), width: body.width, height: body.height).id
        }
        let anna = try member("Anna", color: red, cap: false), ben = try member("Ben", color: blue, cap: true)

        let backdrop = place()
        try write(FrameLayers(layers: [FrameLayer(drawing: PKDrawing(strokes: backdrop))]).data(), to: store.backgroundDrawingURL(project: id, scene: scene.id))
        try write(FrameLayers.picture(of: [FrameLayer(drawing: PKDrawing(strokes: backdrop))], size: page)?.pngData(), to: store.backgroundImageURL(project: id, scene: scene.id))

        func character(_ member: UUID, name: String, color: UIColor, cap: Bool, x: Double) throws -> Cutout {
            let cutout = Cutout(name: name, x: x, y: 0.5, width: 320, height: 600, scale: 0.75, talks: true, blinks: true, member: member)
            try write(picture(of: figure(color, cap: cap, mouth: .shut, eyes: .open), in: body), to: store.cutoutURL(project: id, cutout: cutout.id))
            try write(picture(of: figure(color, cap: cap, mouth: .open, eyes: .open), in: body), to: store.cutoutOpenURL(project: id, cutout: cutout.id))
            try write(picture(of: figure(color, cap: cap, mouth: .shut, eyes: .shut), in: body), to: store.cutoutShutURL(project: id, cutout: cutout.id))
            return cutout
        }

        struct Line {
            var text: String
            var speaker: UUID?
            var form: LineForm
            var shot: Shot
            var motion: PanelMotion
        }
        let lines = [
            Line(text: "A windy afternoon on the hill.", speaker: nil, form: .told, shot: .whole, motion: .none),
            Line(text: "Same time tomorrow?", speaker: anna, form: .said, shot: .member(anna), motion: .closeUp),
            Line(text: "She forgot the kite again.", speaker: ben, form: .thought, shot: .member(ben), motion: .closeUp),
            Line(text: "Bring the kite this time!", speaker: ben, form: .shouted, shot: .everyone, motion: .closeUp),
            Line(text: "And she did.", speaker: nil, form: .told, shot: .everyone, motion: .zoomOut)
        ]
        for (index, line) in lines.enumerated() {
            var panel = Panel(sceneID: scene.id, text: line.text, stillDuration: 2.6)
            panel.speaker = line.speaker
            panel.lineForm = line.form
            // Each panel has its own copies, as "Copy to panels" in Staging makes them.
            panel.cutouts = [try character(anna, name: "Anna", color: red, cap: false, x: 0.3), try character(ben, name: "Ben", color: blue, cap: true, x: 0.62)]
            let boxes = panel.cutouts.filter { cutout in
                if case .member(let id) = line.shot { return cutout.member == id }
                return true
            }.map { $0.box(canvasWidth: page.width, canvasHeight: page.height) }
            if line.shot != .whole, let close = Shots.close(on: boxes) {
                panel.zoomWidth = close.width
                panel.zoomX = min(max(close.x, close.width / 2), 1 - close.width / 2)
                panel.zoomY = min(max(close.y, close.width / 2), 1 - close.width / 2)
                panel.motion = line.motion
            }
            if var bubble = panel.lineBubble(color: line.form == .told ? .yellow : .paper, canvasWidth: page.width, canvasHeight: page.height) {
                // The last line comes once the picture has pulled back far enough to show it.
                if line.motion == .zoomOut { bubble.start = 1.2 }
                panel.bubbles = [bubble]
            }
            panel.fadeIn = index == 0
            panel.fadeOut = index == lines.count - 1
            panels.append(panel)
        }
        return try store.save(StoryProject(id: id, title: SampleStory.talk.name, scenes: [scene], panels: panels))
    }

    // MARK: A boat on the waves

    private func sky() -> [PKStroke] {
        var strokes: [PKStroke] = [oval(CGPoint(x: 1560, y: 210), 96, nil, yellow, width: 12)]
        for (x, y) in [(CGFloat(380), CGFloat(230)), (900, 150)] {
            strokes.append(line([CGPoint(x: x, y: y), CGPoint(x: x + 40, y: y - 46), CGPoint(x: x + 110, y: y - 60), CGPoint(x: x + 170, y: y - 30), CGPoint(x: x + 240, y: y - 34), CGPoint(x: x + 280, y: y), CGPoint(x: x, y: y)], ink, width: 7))
        }
        return strokes
    }

    private func boatShape() -> [PKStroke] {
        [
            line([CGPoint(x: 20, y: 220), CGPoint(x: 340, y: 220), CGPoint(x: 280, y: 300), CGPoint(x: 80, y: 300), CGPoint(x: 20, y: 220)], brown, width: 12),
            line([CGPoint(x: 180, y: 220), CGPoint(x: 180, y: 20)], ink, width: 10),
            line([CGPoint(x: 180, y: 30), CGPoint(x: 310, y: 190), CGPoint(x: 180, y: 190)], red, width: 10)
        ]
    }

    private func boat() throws -> StoryProject {
        let id = UUID()
        let scene = StoryScene(title: "Scene 1")
        let sea = CGRect(x: 0, y: 0, width: page.width, height: 320)
        let hull = CGRect(x: 0, y: 0, width: 360, height: 320)
        let wings = CGRect(x: 0, y: 0, width: 180, height: 110)

        func waves() throws -> Cutout {
            let cutout = Cutout(name: "Waves", x: 0.5, y: 0.8, width: sea.width, height: sea.height, extraFrames: 3, frameHold: 2)
            for step in 0..<4 {
                let strokes = [(CGFloat(60), CGFloat(0)), (150, 0.33), (240, 0.66)].map { y, lag in
                    wave(from: -20, to: page.width + 20, y: y, height: 26, length: 240, shift: CGFloat(step) / 4 + lag, blue, width: 10)
                }
                let url = step == 0 ? store.cutoutURL(project: id, cutout: cutout.id) : store.cutoutFrameURL(project: id, cutout: cutout.id, index: step)
                try write(picture(of: strokes, in: sea), to: url)
            }
            return cutout
        }

        func gull(x: Double, endX: Double) throws -> Cutout {
            let cutout = Cutout(name: "Gull", x: x, y: 0.26, endX: endX, endY: 0.2, width: wings.width, height: wings.height, extraFrames: 1, frameHold: 3)
            let up = [line([CGPoint(x: 14, y: 30), CGPoint(x: 60, y: 14), CGPoint(x: 90, y: 60), CGPoint(x: 120, y: 14), CGPoint(x: 166, y: 30)], ink, width: 8)]
            let down = [line([CGPoint(x: 14, y: 84), CGPoint(x: 60, y: 62), CGPoint(x: 90, y: 50), CGPoint(x: 120, y: 62), CGPoint(x: 166, y: 84)], ink, width: 8)]
            try write(picture(of: up, in: wings), to: store.cutoutURL(project: id, cutout: cutout.id))
            try write(picture(of: down, in: wings), to: store.cutoutFrameURL(project: id, cutout: cutout.id, index: 1))
            return cutout
        }

        func boatCutout(x: Double, endX: Double?, wiggle: CutoutWiggle) throws -> Cutout {
            let cutout = Cutout(name: "Boat", x: x, y: 0.6, endX: endX, endY: endX == nil ? nil : 0.6, width: hull.width, height: hull.height, wiggle: wiggle)
            try write(picture(of: boatShape(), in: hull), to: store.cutoutURL(project: id, cutout: cutout.id))
            return cutout
        }

        // The boat is behind the waves, so the water runs across its hull.
        var sailing = Panel(sceneID: scene.id, text: "A boat sets out.", stillDuration: 4)
        sailing.cutouts = [try boatCutout(x: 0.2, endX: 0.66, wiggle: .bob), try waves(), try gull(x: 0.75, endX: 0.3)]
        try write(sky(), frame: sailing.frames[0].id, project: id)

        var splash = Panel(sceneID: scene.id, text: "Then a wave.", stillDuration: 2.4)
        splash.cutouts = [try boatCutout(x: 0.66, endX: nil, wiggle: .shake), try waves()]
        var word = Bubble(text: "SPLASH!", style: .shout, x: 0.36, y: 0.34, size: 0.12, start: 0.5, capitals: true, tilt: -8)
        word.pops = true
        word.tailX = word.x
        word.tailY = word.y
        splash.bubbles = [word]
        try write(sky(), frame: splash.frames[0].id, project: id)

        var project = StoryProject(id: id, title: SampleStory.boat.name, scenes: [scene], panels: [sailing, splash])
        project.endCard = TextCard(enabled: true, text: "The end")
        return try store.save(project)
    }
}
