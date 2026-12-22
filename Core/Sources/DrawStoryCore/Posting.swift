import CryptoKit
import Foundation

// Posting a finished video straight to a service. Each poster takes a URLSession so tests can answer for the service.

public enum PostError: Error, LocalizedError, Equatable {
    case invalidWebhook
    case textTooLong(service: String, limit: Int, count: Int)
    case http(service: String, status: Int, message: String)
    case badResponse(service: String, detail: String)
    case notSignedIn(service: String)
    case processingFailed(service: String, detail: String)
    case timedOut(service: String)

    public var errorDescription: String? {
        switch self {
        case .invalidWebhook:
            return "That is not a Discord webhook address. It starts with https://discord.com/api/webhooks/."
        case .textTooLong(let service, let limit, let count):
            return "The text is \(count) characters. \(service) allows \(limit)."
        case .http(let service, let status, let message):
            return "\(service) answered \(status): \(message)"
        case .badResponse(let service, let detail):
            return "\(service) sent an answer that could not be read: \(detail)"
        case .notSignedIn(let service):
            return "Not signed in to \(service)."
        case .processingFailed(let service, let detail):
            return "\(service) could not process the video: \(detail)"
        case .timedOut(let service):
            return "\(service) took too long to process the video. It may still appear; check before posting again."
        }
    }
}

public struct PostOutcome: Equatable, Sendable {
    public var message: String
    public var link: URL?

    public init(message: String, link: URL? = nil) {
        self.message = message
        self.link = link
    }
}

enum HTTP {
    static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    static func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }

    static func fileSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }
}

// MARK: Discord

/// One channel to post to: a webhook made in that channel's settings.
public struct DiscordTarget: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var webhook: String
    /// Optional: post into this thread of the webhook's channel.
    public var threadID: String

    public init(id: UUID = UUID(), name: String, webhook: String, threadID: String = "") {
        self.id = id
        self.name = name
        self.webhook = webhook
        self.threadID = threadID
    }
}

public struct DiscordPoster: Sendable {
    /// Discord's documented default for one uploaded file. Boosted servers allow more.
    public static let defaultLimitBytes = 20 * 1024 * 1024
    public static let textLimit = 2000

    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// The webhook address as a URL, or nil when the text is not one.
    public static func webhookURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https", let host = url.host?.lowercased() else { return nil }
        guard ["discord.com", "discordapp.com", "ptb.discord.com", "canary.discord.com"].contains(host) else { return nil }
        var parts = url.pathComponents.filter { $0 != "/" }
        guard parts.first == "api" else { return nil }
        parts.removeFirst()
        if let version = parts.first, version.hasPrefix("v"), Int(version.dropFirst()) != nil {
            parts.removeFirst()
        }
        guard parts.count == 3, parts[0] == "webhooks", !parts[1].isEmpty, parts[1].allSatisfy(\.isNumber), !parts[2].isEmpty else { return nil }
        return url
    }

    public func post(video: URL, text: String, target: DiscordTarget) async throws -> PostOutcome {
        guard let webhook = DiscordPoster.webhookURL(from: target.webhook), var components = URLComponents(url: webhook, resolvingAgainstBaseURL: false) else {
            throw PostError.invalidWebhook
        }
        guard text.count <= DiscordPoster.textLimit else {
            throw PostError.textTooLong(service: "Discord", limit: DiscordPoster.textLimit, count: text.count)
        }
        // wait=true makes Discord answer with the saved message, so a refused post is reported as an error.
        var query = [URLQueryItem(name: "wait", value: "true")]
        let thread = target.threadID.trimmingCharacters(in: .whitespaces)
        if !thread.isEmpty {
            query.append(URLQueryItem(name: "thread_id", value: thread))
        }
        components.queryItems = query
        guard let url = components.url else { throw PostError.invalidWebhook }

        let boundary = "drawstory-\(UUID().uuidString)"
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("discord-\(UUID().uuidString).body")
        try DiscordPoster.writeBody(to: body, boundary: boundary, video: video, text: text)
        defer { try? FileManager.default.removeItem(at: body) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: body)
        let status = HTTP.status(response)
        guard (200..<300).contains(status) else {
            let size = HTTP.megabytes(HTTP.fileSize(video))
            switch status {
            case 413:
                throw PostError.http(service: "Discord", status: status, message: "the file is too large (\(size)). The default limit is 20 MB; boosted servers allow more.")
            case 404:
                throw PostError.http(service: "Discord", status: status, message: "this webhook address is not known. It may have been deleted in the channel's settings.")
            case 429:
                throw PostError.http(service: "Discord", status: status, message: "too many posts in a short time. Wait a minute and try again.")
            default:
                throw PostError.http(service: "Discord", status: status, message: HTTP.object(data)["message"] as? String ?? "no reason given")
            }
        }
        return PostOutcome(message: "Posted to \(target.name).")
    }

    /// Writes the multipart body: the message as `payload_json`, then the video as `files[0]`.
    static func writeBody(to url: URL, boundary: String, video: URL, text: String) throws {
        var payload: [String: Any] = ["allowed_mentions": ["parse": [String]()]]
        if !text.isEmpty {
            payload["content"] = text
        }
        let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let name = video.lastPathComponent.replacingOccurrences(of: "\"", with: "'")

        FileManager.default.createFile(atPath: url.path, contents: nil)
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        func write(_ string: String) throws {
            try out.write(contentsOf: Data(string.utf8))
        }
        try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"payload_json\"\r\nContent-Type: application/json\r\n\r\n")
        try out.write(contentsOf: json)
        try write("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"files[0]\"; filename=\"\(name)\"\r\nContent-Type: video/mp4\r\n\r\n")
        let input = try FileHandle(forReadingFrom: video)
        defer { try? input.close() }
        while let chunk = try input.read(upToCount: 1_048_576), !chunk.isEmpty {
            try out.write(contentsOf: chunk)
        }
        try write("\r\n--\(boundary)--\r\n")
    }
}

// MARK: Bluesky

public struct BlueskyAccount: Codable, Equatable, Sendable {
    public var handle: String
    public var appPassword: String

    public init(handle: String, appPassword: String) {
        self.handle = handle
        self.appPassword = appPassword
    }
}

/// Posts a video the way Bluesky's "Uploading Video" guide recommends: the video service processes the file first,
/// then the post is created with the processed video attached.
public struct BlueskyPoster: Sendable {
    public static let textLimit = 300

    let session: URLSession
    public var entryway = URL(string: "https://bsky.social")!
    public var videoService = URL(string: "https://video.bsky.app")!
    public var pollSeconds = 1.0
    public var maxPolls = 300

    public init(session: URLSession = .shared) {
        self.session = session
    }

    struct Session {
        var did: String
        var handle: String
        var accessToken: String
        var server: URL
    }

    /// Signs in and returns the account's handle. Used to check a handle and app password when they are saved.
    public func checkSignIn(_ account: BlueskyAccount) async throws -> String {
        try await signIn(account).handle
    }

    public func post(video: URL, text: String, alt: String, width: Int, height: Int, account: BlueskyAccount) async throws -> PostOutcome {
        guard text.count <= BlueskyPoster.textLimit else {
            throw PostError.textTooLong(service: "Bluesky", limit: BlueskyPoster.textLimit, count: text.count)
        }
        let signedIn = try await signIn(account)

        // 1. A short-lived token that lets the video service save the processed file to the account's server.
        var auth = URLComponents(url: signedIn.server.appendingPathComponent("xrpc/com.atproto.server.getServiceAuth"), resolvingAgainstBaseURL: false)!
        auth.queryItems = [
            URLQueryItem(name: "aud", value: "did:web:\(signedIn.server.host ?? "")"),
            URLQueryItem(name: "lxm", value: "com.atproto.repo.uploadBlob"),
            URLQueryItem(name: "exp", value: String(Int(Date().timeIntervalSince1970) + 1800))
        ]
        var authRequest = URLRequest(url: auth.url!)
        authRequest.setValue("Bearer \(signedIn.accessToken)", forHTTPHeaderField: "Authorization")
        let authAnswer = try await json(authRequest)
        guard let serviceToken = authAnswer["token"] as? String else {
            throw PostError.badResponse(service: "Bluesky", detail: "no upload token")
        }

        // 2. Upload to the video service.
        var upload = URLComponents(url: videoService.appendingPathComponent("xrpc/app.bsky.video.uploadVideo"), resolvingAgainstBaseURL: false)!
        upload.queryItems = [URLQueryItem(name: "did", value: signedIn.did), URLQueryItem(name: "name", value: video.lastPathComponent)]
        var uploadRequest = URLRequest(url: upload.url!)
        uploadRequest.httpMethod = "POST"
        uploadRequest.setValue("Bearer \(serviceToken)", forHTTPHeaderField: "Authorization")
        uploadRequest.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        let (uploadData, uploadResponse) = try await session.upload(for: uploadRequest, fromFile: video)
        var job = BlueskyPoster.jobStatus(HTTP.object(uploadData))
        // A video the service has seen before comes back as an error that still carries the finished file.
        if job["blob"] == nil, job["jobId"] == nil {
            let status = HTTP.status(uploadResponse)
            throw PostError.http(service: "Bluesky", status: status, message: BlueskyPoster.reason(HTTP.object(uploadData)))
        }

        // 3. Wait until processing gives back the file reference.
        var polls = 0
        while job["blob"] == nil {
            if (job["state"] as? String) == "JOB_STATE_FAILED" {
                throw PostError.processingFailed(service: "Bluesky", detail: BlueskyPoster.reason(job))
            }
            guard polls < maxPolls, let jobID = job["jobId"] as? String else {
                throw PostError.timedOut(service: "Bluesky")
            }
            polls += 1
            try await Task.sleep(nanoseconds: UInt64(pollSeconds * 1_000_000_000))
            var statusURL = URLComponents(url: videoService.appendingPathComponent("xrpc/app.bsky.video.getJobStatus"), resolvingAgainstBaseURL: false)!
            statusURL.queryItems = [URLQueryItem(name: "jobId", value: jobID)]
            let (data, _) = try await session.data(for: URLRequest(url: statusURL.url!))
            let next = BlueskyPoster.jobStatus(HTTP.object(data))
            if !next.isEmpty {
                job = next.merging(["jobId": jobID]) { current, _ in current }
            }
        }
        guard let blob = job["blob"] else { throw PostError.timedOut(service: "Bluesky") }

        // 4. The post itself.
        var embed: [String: Any] = [
            "$type": "app.bsky.embed.video",
            "video": blob,
            "aspectRatio": ["width": width, "height": height]
        ]
        if !alt.isEmpty {
            embed["alt"] = alt
        }
        let record: [String: Any] = [
            "$type": "app.bsky.feed.post",
            "text": text,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "langs": ["en"],
            "embed": embed
        ]
        var create = URLRequest(url: signedIn.server.appendingPathComponent("xrpc/com.atproto.repo.createRecord"))
        create.httpMethod = "POST"
        create.setValue("Bearer \(signedIn.accessToken)", forHTTPHeaderField: "Authorization")
        create.setValue("application/json", forHTTPHeaderField: "Content-Type")
        create.httpBody = try JSONSerialization.data(withJSONObject: ["repo": signedIn.did, "collection": "app.bsky.feed.post", "record": record])
        let created = try await json(create)
        guard let uri = created["uri"] as? String, let key = uri.split(separator: "/").last else {
            throw PostError.badResponse(service: "Bluesky", detail: "no post address")
        }
        return PostOutcome(message: "Posted as \(signedIn.handle).", link: URL(string: "https://bsky.app/profile/\(signedIn.handle)/post/\(key)"))
    }

    func signIn(_ account: BlueskyAccount) async throws -> Session {
        var handle = account.handle.trimmingCharacters(in: .whitespacesAndNewlines)
        if handle.hasPrefix("@") {
            handle.removeFirst()
        }
        guard !handle.isEmpty, !account.appPassword.isEmpty else { throw PostError.notSignedIn(service: "Bluesky") }
        var request = URLRequest(url: entryway.appendingPathComponent("xrpc/com.atproto.server.createSession"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["identifier": handle, "password": account.appPassword])
        let answer = try await json(request)
        guard let did = answer["did"] as? String, let token = answer["accessJwt"] as? String else {
            throw PostError.badResponse(service: "Bluesky", detail: "no session")
        }
        // The account's own server is listed in its DID document. The upload token must name that server.
        var server = entryway
        if let document = answer["didDoc"] as? [String: Any], let services = document["service"] as? [[String: Any]] {
            for service in services where (service["id"] as? String)?.hasSuffix("#atproto_pds") == true {
                if let endpoint = service["serviceEndpoint"] as? String, let url = URL(string: endpoint) {
                    server = url
                }
            }
        }
        return Session(did: did, handle: answer["handle"] as? String ?? handle, accessToken: token, server: server)
    }

    private func json(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await session.data(for: request)
        let status = HTTP.status(response)
        let object = HTTP.object(data)
        guard (200..<300).contains(status) else {
            throw PostError.http(service: "Bluesky", status: status, message: BlueskyPoster.reason(object))
        }
        return object
    }

    /// The job status, whether the service sends it bare or wrapped in `jobStatus`.
    static func jobStatus(_ object: [String: Any]) -> [String: Any] {
        object["jobStatus"] as? [String: Any] ?? object
    }

    static func reason(_ object: [String: Any]) -> String {
        object["message"] as? String ?? object["error"] as? String ?? "no reason given"
    }
}

// MARK: Google sign-in and YouTube

public struct GoogleTokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String?, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    public var isFresh: Bool {
        expiresAt.timeIntervalSinceNow > 60
    }
}

/// Google's sign-in for installed apps: the browser asks the person, and the app receives a code on its own URL scheme.
/// The client ID comes from the person's own Google Cloud project (type "iOS"), so there is no client secret.
public enum GoogleOAuth {
    public static let scope = "https://www.googleapis.com/auth/youtube.upload"
    static let suffix = ".apps.googleusercontent.com"

    /// "123-abc.apps.googleusercontent.com" gives "com.googleusercontent.apps.123-abc". nil when the text is not a client ID.
    public static func redirectScheme(clientID: String) -> String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = trimmed.dropLast(suffix.count)
        guard !prefix.isEmpty, prefix.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return "com.googleusercontent.apps.\(prefix)"
    }

    public static func redirectURI(clientID: String) -> String? {
        redirectScheme(clientID: clientID).map { "\($0):/oauth2redirect" }
    }

    public static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
        return base64URL(Data(bytes))
    }

    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    public static func authorizationURL(clientID: String, challenge: String, state: String) -> URL? {
        guard let redirect = redirectURI(clientID: clientID) else { return nil }
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID.trimmingCharacters(in: .whitespacesAndNewlines)),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]
        return components.url
    }

    /// Reads the code out of the address Google sends the person back to.
    public static func code(fromCallback url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }
        if let error = value("error") {
            throw PostError.http(service: "Google", status: 0, message: error == "access_denied" ? "sign-in was declined." : error)
        }
        guard value("state") == expectedState, let code = value("code"), !code.isEmpty else {
            throw PostError.badResponse(service: "Google", detail: "the sign-in answer did not match this request")
        }
        return code
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public struct GoogleTokenClient: Sendable {
    let session: URLSession
    public var endpoint = URL(string: "https://oauth2.googleapis.com/token")!

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func exchange(code: String, clientID: String, verifier: String) async throws -> GoogleTokens {
        guard let redirect = GoogleOAuth.redirectURI(clientID: clientID) else { throw PostError.notSignedIn(service: "Google") }
        return try await request([
            "grant_type": "authorization_code",
            "code": code,
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            "redirect_uri": redirect,
            "code_verifier": verifier
        ], keeping: nil)
    }

    /// A new access token from the saved refresh token. Google usually does not send the refresh token again, so the old one is kept.
    public func refresh(_ tokens: GoogleTokens, clientID: String) async throws -> GoogleTokens {
        guard let refresh = tokens.refreshToken else { throw PostError.notSignedIn(service: "YouTube") }
        return try await request([
            "grant_type": "refresh_token",
            "refresh_token": refresh,
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        ], keeping: refresh)
    }

    private func request(_ fields: [String: String], keeping refresh: String?) async throws -> GoogleTokens {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await session.data(for: request)
        let object = HTTP.object(data)
        let status = HTTP.status(response)
        guard (200..<300).contains(status), let access = object["access_token"] as? String else {
            let reason = object["error_description"] as? String ?? object["error"] as? String ?? "no reason given"
            throw PostError.http(service: "Google", status: status, message: reason)
        }
        let lifetime = (object["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        return GoogleTokens(accessToken: access, refreshToken: object["refresh_token"] as? String ?? refresh, expiresAt: Date().addingTimeInterval(lifetime))
    }
}

public enum YouTubePrivacy: String, Codable, CaseIterable, Sendable {
    case `private`, unlisted, `public`

    public var label: String {
        switch self {
        case .private: return "Private"
        case .unlisted: return "Unlisted"
        case .public: return "Public"
        }
    }
}

/// Uploads with YouTube's resumable protocol: one request describes the video and gets an upload address, a second sends the file.
public struct YouTubeUploader: Sendable {
    public static let titleLimit = 100

    let session: URLSession
    public var endpoint = URL(string: "https://youtube.googleapis.com/upload/youtube/v3/videos")!

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func upload(video: URL, title: String, description: String, privacy: YouTubePrivacy, madeForKids: Bool, accessToken: String) async throws -> PostOutcome {
        guard title.count <= YouTubeUploader.titleLimit else {
            throw PostError.textTooLong(service: "A YouTube title", limit: YouTubeUploader.titleLimit, count: title.count)
        }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "uploadType", value: "resumable"), URLQueryItem(name: "part", value: "snippet,status")]
        var start = URLRequest(url: components.url!)
        start.httpMethod = "POST"
        start.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        start.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        start.setValue("video/mp4", forHTTPHeaderField: "X-Upload-Content-Type")
        start.setValue(String(HTTP.fileSize(video)), forHTTPHeaderField: "X-Upload-Content-Length")
        // The privacy status is always sent: YouTube's default when it is left out is public.
        let metadata: [String: Any] = [
            "snippet": ["title": title.isEmpty ? "Untitled" : title, "description": description, "categoryId": "1"],
            "status": ["privacyStatus": privacy.rawValue, "selfDeclaredMadeForKids": madeForKids]
        ]
        start.httpBody = try JSONSerialization.data(withJSONObject: metadata)
        let (startData, startResponse) = try await session.data(for: start)
        guard (200..<300).contains(HTTP.status(startResponse)), let location = (startResponse as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"), let uploadURL = URL(string: location) else {
            throw PostError.http(service: "YouTube", status: HTTP.status(startResponse), message: YouTubeUploader.reason(startData))
        }

        var send = URLRequest(url: uploadURL)
        send.httpMethod = "PUT"
        send.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: send, fromFile: video)
        guard (200..<300).contains(HTTP.status(response)) else {
            throw PostError.http(service: "YouTube", status: HTTP.status(response), message: YouTubeUploader.reason(data))
        }
        guard let id = HTTP.object(data)["id"] as? String else {
            throw PostError.badResponse(service: "YouTube", detail: "no video id")
        }
        return PostOutcome(message: "Uploaded as \(privacy.label.lowercased()).", link: URL(string: "https://youtu.be/\(id)"))
    }

    static func reason(_ data: Data) -> String {
        let error = HTTP.object(data)["error"] as? [String: Any]
        return error?["message"] as? String ?? "no reason given"
    }
}
