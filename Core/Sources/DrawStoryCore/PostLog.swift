import Foundation

/// One line of a project's history of exports and posts.
public struct PostRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    /// "Files", "Discord", "Bluesky" or "YouTube".
    public var service: String
    /// Which channel or account, when there is one.
    public var target: String
    public var succeeded: Bool
    /// What happened, in words for the person using the app.
    public var message: String
    /// Where the post can be opened, when the service gives a link.
    public var link: URL?

    public init(id: UUID = UUID(), date: Date = Date(), service: String, target: String = "", succeeded: Bool, message: String, link: URL? = nil) {
        self.id = id
        self.date = date
        self.service = service
        self.target = target
        self.succeeded = succeeded
        self.message = message
        self.link = link
    }
}

public extension ProjectStore {
    func postLogFile(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("posts.json")
    }

    /// Newest first. An unreadable or missing file gives an empty history.
    func postLog(_ project: UUID) -> [PostRecord] {
        guard let data = try? Data(contentsOf: postLogFile(project)), let records = try? ProjectStore.decoder.decode([PostRecord].self, from: data) else { return [] }
        return records.sorted { $0.date > $1.date }
    }

    func appendToPostLog(_ records: [PostRecord], project: UUID) throws {
        let all = postLog(project) + records
        try FileManager.default.createDirectory(at: directory(for: project), withIntermediateDirectories: true)
        try ProjectStore.encoder.encode(all).write(to: postLogFile(project), options: .atomic)
    }
}
