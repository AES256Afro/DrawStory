import Foundation

/// The panels' texts as a SubRip (.srt) file to go with the exported video.
public enum Subtitles {
    /// One numbered cue for every panel that has text, in story order and timed with `project.timeline`, so the
    /// times already count a title card. A panel without text gets no cue and no number, but the cues after it keep
    /// their place in time. A project where no panel has text gives an empty string.
    public static func srt(for project: StoryProject) -> String {
        var cues: [String] = []
        for entry in project.timeline {
            let text = cueText(project.panels[entry.index].text)
            if text.isEmpty { continue }
            cues.append("\(cues.count + 1)\n\(timestamp(entry.start)) --> \(timestamp(entry.start + entry.duration))\n\(text)\n\n")
        }
        return cues.joined()
    }

    /// Writes the cues as UTF-8. A file already at `url` is replaced. A project without text gives an empty file.
    public static func write(project: StoryProject, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(srt(for: project).utf8).write(to: url, options: .atomic)
    }

    /// 3.5 -> "00:00:03,500", 3661.25 -> "01:01:01,250".
    static func timestamp(_ seconds: Double) -> String {
        // Rounded once as a whole number of milliseconds, so 59.9996 becomes 00:01:00,000 and not 00:00:59,1000.
        let total = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", total / 3_600_000, total / 60_000 % 60, total / 1000 % 60, total % 1000)
    }

    /// A panel's text as the lines of one cue. A player takes an empty line for the end of the cue and would drop
    /// what follows it, so lines without any text are left out.
    static func cueText(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
