import Foundation

/// How a line of a script is said. It picks the kind of bubble the line is put in.
public enum LineForm: String, Codable, CaseIterable, Sendable {
    case said, thought, shouted, whispered, told

    public var label: String {
        switch self {
        case .said: return "Says"
        case .thought: return "Thinks"
        case .shouted: return "Shouts"
        case .whispered: return "Whispers"
        case .told: return "Narration"
        }
    }

    public var bubbleStyle: BubbleStyle {
        switch self {
        case .said: return .speech
        case .thought: return .thought
        case .shouted: return .shout
        case .whispered: return .whisper
        case .told: return .box
        }
    }

    // A form this version does not know reads as said.
    public init(from decoder: Decoder) throws {
        self = LineForm(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .said
    }
}

/// One paragraph of a script: who says it, how, and the words.
public struct ScriptLine: Equatable, Sendable {
    public var speaker: String?
    public var form: LineForm
    public var text: String

    public init(speaker: String? = nil, form: LineForm = .said, text: String) {
        self.speaker = speaker
        self.form = form
        self.text = text
    }
}

/// Reads a script written the way people write them: a paragraph per line, with a name and a colon in front of
/// what a character says.
///
///     ANNA: Same time tomorrow?
///     Ben (thinks): She forgot the kite.
///     NARRATOR: The next day it rained.
///     [The wind picks up.]
///     A paragraph with no name is a panel with those words and no speaker.
public enum ScriptLines {
    /// The names that mean no character speaks: the line is narration.
    static let narrators: Set<String> = ["narrator", "narration", "caption", "text", "title"]

    public static func parse(_ text: String) -> [ScriptLine] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .reduce(into: [[String]]()) { paragraphs, line in
                // An empty line ends a paragraph; lines that follow each other belong to one.
                if line.isEmpty {
                    paragraphs.append([])
                } else if paragraphs.isEmpty {
                    paragraphs.append([line])
                } else {
                    paragraphs[paragraphs.count - 1].append(line)
                }
            }
            .flatMap { lines -> [String] in
                // Inside a paragraph a line that starts with a name starts a new line of the script.
                var parts: [String] = []
                for line in lines {
                    if parts.isEmpty || named(line) != nil || bracketed(line) != nil {
                        parts.append(line)
                    } else {
                        parts[parts.count - 1] += " " + line
                    }
                }
                return parts
            }
            .compactMap(line(from:))
    }

    static func line(from paragraph: String) -> ScriptLine? {
        let paragraph = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !paragraph.isEmpty else { return nil }
        if let inner = bracketed(paragraph) {
            return inner.isEmpty ? nil : ScriptLine(form: .told, text: inner)
        }
        guard let (name, form, words) = named(paragraph), !words.isEmpty else {
            return ScriptLine(text: paragraph)
        }
        if narrators.contains(name.lowercased()) {
            return ScriptLine(form: .told, text: words)
        }
        return ScriptLine(speaker: display(name), form: form, text: words)
    }

    /// The words inside one pair of square brackets or round brackets that holds the whole paragraph.
    private static func bracketed(_ paragraph: String) -> String? {
        for (open, close) in [("[", "]"), ("(", ")")] where paragraph.hasPrefix(open) && paragraph.hasSuffix(close) && paragraph.count >= 2 {
            let inner = String(paragraph.dropFirst().dropLast())
            guard !inner.contains(open), !inner.contains(close) else { continue }
            return inner.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// A paragraph that starts with a name and a colon: the name, how the line is said, and the words. A name
    /// is at most three words, without sentence marks, so "Note: bring the kite. Then go" is read as a name but
    /// "She said to him and to me: go" is not.
    private static func named(_ paragraph: String) -> (name: String, form: LineForm, words: String)? {
        guard let colon = paragraph.firstIndex(of: ":") else { return nil }
        var head = String(paragraph[..<colon]).trimmingCharacters(in: .whitespaces)
        let words = String(paragraph[paragraph.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        var form = LineForm.said
        if head.hasSuffix(")"), let open = head.lastIndex(of: "(") {
            let note = head[head.index(after: open)...].dropLast().lowercased()
            head = String(head[..<open]).trimmingCharacters(in: .whitespaces)
            if note.contains("think") || note.contains("thought") {
                form = .thought
            } else if note.contains("shout") || note.contains("yell") || note.contains("loud") || note.contains("scream") {
                form = .shouted
            } else if note.contains("whisper") || note.contains("quiet") || note.contains("soft") {
                form = .whispered
            }
        }
        let parts = head.split(separator: " ")
        guard !head.isEmpty, head.count <= 30, parts.count <= 3, head.first?.isLetter == true,
              head.rangeOfCharacter(from: CharacterSet(charactersIn: ".,!?;\"")) == nil,
              // A web address has two strokes after its colon.
              !words.hasPrefix("//") else { return nil }
        return (head, form, words)
    }

    /// A name written all in capitals, as scripts do, reads as a name: ANNA becomes Anna.
    static func display(_ name: String) -> String {
        guard name == name.uppercased(), name != name.lowercased() else { return name }
        return name.lowercased().split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// The cast member a script's name means: the same name, whatever its capitals.
    public static func member(named name: String, in cast: [CastMember]) -> CastMember? {
        let wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
        return cast.first { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == wanted }
    }
}

/// Where a panel's close part goes so that it shows certain things.
public enum Shots {
    /// The close part that shows all of `boxes` (unit rectangles from the top left) with `margin` of their size
    /// around them: its middle and its width as a panel stores them. nil when there is nothing to show.
    public static func close(on boxes: [CGRect], margin: Double = 0.3) -> (x: Double, y: Double, width: Double)? {
        let shown = boxes.filter { $0.width > 0 && $0.height > 0 }
        guard var all = shown.first else { return nil }
        for box in shown.dropFirst() { all = all.union(box) }
        // The close part has the picture's own shape, so as shares of the picture it is as high as it is wide.
        let needed = max(all.width, all.height) * (1 + max(0, margin))
        let width = min(max(needed, Panel.closeWidths.lowerBound), Panel.closeWidths.upperBound)
        return (min(max(all.midX, 0), 1), min(max(all.midY, 0), 1), width)
    }
}

public extension Panel {
    /// The panel's text as a bubble of the kind its line asks for, sized and placed for what the video shows of
    /// the picture: all of it, or the close part of a close-up. When the speaker stands on the panel the bubble
    /// sits beside that character's head, on the side toward the middle, with its tail on the head. nil when
    /// the panel has no text.
    func lineBubble(color: BubbleColor = .paper, font: BubbleFont = .standard, canvasWidth: Double, canvasHeight: Double) -> Bubble? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        let view = motion == .closeUp ? closeRect : CGRect(x: 0, y: 0, width: 1, height: 1)
        var bubble = Bubble(text: words, style: lineForm.bubbleStyle, x: view.midX, y: view.minY + 0.2 * view.height,
                            width: Bubble.defaultWidth * view.width, size: Bubble.defaultSize * view.width, font: font, color: color)
        var tail: (x: Double, y: Double)?
        if lineForm == .told {
            bubble.y = view.minY + 0.12 * view.height
        } else if let speaker, let cutout = cutouts.first(where: { $0.member == speaker }) {
            let box = cutout.box(canvasWidth: canvasWidth, canvasHeight: canvasHeight)
            let side: Double = box.midX < view.midX ? 1 : -1
            bubble.x = box.midX + side * (box.width / 2 + 0.2 * view.width)
            bubble.y = box.minY + 0.06 * view.height
            tail = (box.midX + side * box.width * 0.25, box.minY + box.height * 0.2)
        }
        // Kept inside what shows, so no part of it is cut off in a close-up.
        bubble.x = min(max(bubble.x, view.minX + 0.22 * view.width), view.maxX - 0.22 * view.width)
        bubble.y = min(max(bubble.y, view.minY + 0.12 * view.height), view.maxY - 0.12 * view.height)
        bubble.tailX = min(max(tail?.x ?? bubble.x + Bubble.defaultTailOffset.x * view.width, 0), 1)
        bubble.tailY = min(max(tail?.y ?? bubble.y + Bubble.defaultTailOffset.y * view.height, 0), 1)
        return bubble
    }
}
