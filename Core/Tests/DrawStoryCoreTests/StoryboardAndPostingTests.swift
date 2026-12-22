import AVFoundation
import XCTest
@testable import DrawStoryCore

/// Answers for a service inside the test process. Nothing leaves the machine.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest, Data) -> (Int, [String: String], Data))?
    nonisolated(unsafe) static var requests: [(request: URLRequest, body: Data)] = []

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func reset(_ handler: @escaping (URLRequest, Data) -> (Int, [String: String], Data)) {
        requests = []
        self.handler = handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let body = StubProtocol.body(of: request)
        StubProtocol.requests.append((request, body))
        let (status, headers, data) = StubProtocol.handler?(request, body) ?? (500, [:], Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private func json(_ object: Any) -> Data {
    try! JSONSerialization.data(withJSONObject: object)
}

private func object(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

private func query(_ request: URLRequest) -> [String: String] {
    var result: [String: String] = [:]
    for item in URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
        result[item.name] = item.value
    }
    return result
}

final class StoryboardAndPostingTests: XCTestCase {
    private var root: URL!
    private var store: ProjectStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = ProjectStore(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        StubProtocol.handler = nil
    }

    private func fakeVideo(bytes: Int = 2048) throws -> URL {
        let url = root.appendingPathComponent("Cat and glass.mp4")
        try Data(repeating: 7, count: bytes).write(to: url)
        return url
    }

    // MARK: Scenes

    func testProjectFileFromVersion01BecomesOneScene() throws {
        let id = UUID()
        let first = UUID()
        let second = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":1,"height":1080,"id":"\(id.uuidString)",
         "panels":[{"id":"\(first.uuidString)","stillDuration":2,"voiceEffect":"normal"},
                   {"id":"\(second.uuidString)","stillDuration":2,"voiceDuration":4.4,"voiceEffect":"high"}],
         "title":"Hill and kite","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))

        let project = try store.load(id)
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(project.scenes.count, 1)
        XCTAssertEqual(project.panels.map(\.id), [first, second])
        XCTAssertEqual(project.panels.map(\.sceneID), [project.scenes[0].id, project.scenes[0].id])
        XCTAssertEqual(project.panels.map(\.text), ["", ""])
        XCTAssertEqual(project.panels[1].voiceEffect, .high)
        XCTAssertEqual(project.totalDuration, 6.4, accuracy: 0.001)
    }

    func testSceneOperationsKeepPanelsGroupedInSceneOrder() {
        var project = StoryProject(title: "Scenes")
        let one = project.scenes[0].id
        XCTAssertEqual(project.panels.count, 1)
        XCTAssertEqual(project.panels[0].sceneID, one)

        XCTAssertEqual(project.addPanel(inScene: one), 1)
        XCTAssertEqual(project.addScene(), 2)
        let two = project.scenes[1].id
        XCTAssertEqual(project.scenes[1].title, "Scene 2")
        XCTAssertEqual(project.addPanel(inScene: one), 2, "a new panel of scene 1 goes before scene 2's panels")
        XCTAssertEqual(project.panels.map(\.sceneID), [one, one, one, two])
        XCTAssertEqual(project.label(forPanelAt: 2), "1.3")
        XCTAssertEqual(project.label(forPanelAt: 3), "2.1")
        XCTAssertEqual(project.insertPanel(after: 3), 4)
        XCTAssertEqual(project.panels[4].sceneID, two)

        let moved = project.panels[1].id
        XCTAssertEqual(project.movePanel(at: 1, by: 1), 2)
        XCTAssertEqual(project.panels[2].id, moved)
        XCTAssertNil(project.movePanel(at: 2, by: 1), "a panel does not move into the next scene")
        XCTAssertNil(project.movePanel(at: 0, by: -1))

        XCTAssertEqual(project.duration(ofScene: two), 4.0, accuracy: 0.001)
        XCTAssertEqual(project.onlyScene(two).panels.count, 2)
        XCTAssertEqual(project.removeScene(two).count, 2)
        XCTAssertEqual(project.scenes.map(\.id), [one])
        XCTAssertTrue(project.removeScene(one).isEmpty, "the last scene stays")
        XCTAssertEqual(project.panels.count, 3)
    }

    func testEmptySceneGetsItsPanelInTheRightPlace() {
        var project = StoryProject(title: "Empty scene")
        let one = project.scenes[0].id
        project.addScene()
        project.addScene()
        let two = project.scenes[1].id
        let three = project.scenes[2].id
        project.panels.removeAll { $0.sceneID == two }
        XCTAssertEqual(project.panels.map(\.sceneID), [one, three])
        XCTAssertEqual(project.addPanel(inScene: two), 1)
        XCTAssertEqual(project.panels.map(\.sceneID), [one, two, three])
    }

    func testNormalizeRegroupsAndAdoptsStrayPanels() {
        let a = StoryScene(title: "A")
        let b = StoryScene(title: "B")
        let panels = [Panel(sceneID: b.id, text: "b1"), Panel(sceneID: a.id, text: "a1"), Panel(sceneID: UUID(), text: "stray"), Panel(sceneID: b.id, text: "b2")]
        let project = StoryProject(title: "Mixed", scenes: [a, b], panels: panels)
        XCTAssertEqual(project.panels.map(\.text), ["a1", "stray", "b1", "b2"])
    }

    // MARK: One take for a whole scene

    func testTakeIsSplitAtPauses() throws {
        let take = root.appendingPathComponent("scene.m4a")
        try writePattern(to: take, parts: [(true, 1.0), (false, 1.0), (true, 0.8), (false, 0.9), (true, 0.5), (false, 0.3)])

        let segments = try VoiceSplitter.speechSegments(in: take)
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments[0].lowerBound, 0.0, accuracy: 0.2)
        XCTAssertEqual(segments[0].upperBound, 1.1, accuracy: 0.2)
        XCTAssertEqual(segments[1].lowerBound, 1.9, accuracy: 0.2)
        XCTAssertEqual(segments[2].lowerBound, 3.6, accuracy: 0.2)

        XCTAssertEqual(VoiceSplitter.assign(segments, toPanels: 5).count, 3, "fewer parts than panels: the later panels get nothing")
        let two = VoiceSplitter.assign(segments, toPanels: 2)
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two[1].lowerBound, segments[1].lowerBound)
        XCTAssertEqual(two[1].upperBound, segments[2].upperBound, "extra parts stay with the last panel")
        XCTAssertTrue(VoiceSplitter.assign(segments, toPanels: 0).isEmpty)

        let outputs = [root.appendingPathComponent("p1.m4a"), root.appendingPathComponent("p2.m4a")]
        try VoiceSplitter.cut(take, ranges: two, to: outputs)
        XCTAssertEqual(VoiceProcessor.duration(of: outputs[0]), two[0].upperBound - two[0].lowerBound, accuracy: 0.15)
        XCTAssertEqual(VoiceProcessor.duration(of: outputs[1]), two[1].upperBound - two[1].lowerBound, accuracy: 0.15)
    }

    func testSilentTakeHasNoParts() throws {
        let take = root.appendingPathComponent("silent.m4a")
        try writePattern(to: take, parts: [(false, 1.5)])
        XCTAssertTrue(try VoiceSplitter.speechSegments(in: take).isEmpty)
    }

    // MARK: Post history

    func testPostLogKeepsNewestFirst() throws {
        let project = try store.create(title: "Log")
        XCTAssertTrue(store.postLog(project.id).isEmpty)
        try store.appendToPostLog([PostRecord(date: Date(timeIntervalSince1970: 100), service: "Files", succeeded: true, message: "Saved.")], project: project.id)
        try store.appendToPostLog([PostRecord(date: Date(timeIntervalSince1970: 200), service: "Discord", target: "#animation", succeeded: false, message: "Refused.", link: URL(string: "https://example.org/x"))], project: project.id)
        let log = store.postLog(project.id)
        XCTAssertEqual(log.map(\.service), ["Discord", "Files"])
        XCTAssertEqual(log[0].link?.absoluteString, "https://example.org/x")
        XCTAssertFalse(log[0].succeeded)
    }

    // MARK: Discord

    func testDiscordWebhookAddressCheck() {
        XCTAssertNotNil(DiscordPoster.webhookURL(from: " https://discord.com/api/webhooks/123456/AbC-def_1 \n"))
        XCTAssertNotNil(DiscordPoster.webhookURL(from: "https://discord.com/api/v10/webhooks/123456/token"))
        XCTAssertNotNil(DiscordPoster.webhookURL(from: "https://discordapp.com/api/webhooks/123456/token"))
        XCTAssertNil(DiscordPoster.webhookURL(from: "http://discord.com/api/webhooks/123456/token"), "plain http is refused")
        XCTAssertNil(DiscordPoster.webhookURL(from: "https://discord.com.example.org/api/webhooks/123456/token"))
        XCTAssertNil(DiscordPoster.webhookURL(from: "https://discord.com/api/webhooks/not-a-number/token"))
        XCTAssertNil(DiscordPoster.webhookURL(from: "https://discord.com/channels/1/2"))
        XCTAssertNil(DiscordPoster.webhookURL(from: ""))
    }

    func testDiscordBodyCarriesTextAndFile() throws {
        let video = try fakeVideo(bytes: 300)
        let body = root.appendingPathComponent("body")
        try DiscordPoster.writeBody(to: body, boundary: "BOUND", video: video, text: "Hello @everyone")
        let data = try Data(contentsOf: body)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("--BOUND\r\nContent-Disposition: form-data; name=\"payload_json\""))
        XCTAssertTrue(text.contains("\"content\":\"Hello @everyone\""))
        XCTAssertTrue(text.contains("\"allowed_mentions\":{\"parse\":[]}"), "a pasted @everyone must not ping the server")
        XCTAssertTrue(text.contains("name=\"files[0]\"; filename=\"Cat and glass.mp4\"\r\nContent-Type: video/mp4\r\n\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n--BOUND--\r\n"))
        XCTAssertNotNil(data.range(of: Data(repeating: 7, count: 300)))
    }

    func testDiscordPostSucceeds() async throws {
        let video = try fakeVideo()
        StubProtocol.reset { _, _ in (200, ["Content-Type": "application/json"], json(["id": "9", "channel_id": "5"])) }
        let target = DiscordTarget(name: "#animation", webhook: "https://discord.com/api/webhooks/123456/secret-token", threadID: " 777 ")
        let outcome = try await DiscordPoster(session: StubProtocol.session()).post(video: video, text: "New one", target: target)
        XCTAssertEqual(outcome.message, "Posted to #animation.")

        let sent = try XCTUnwrap(StubProtocol.requests.first?.request)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.url?.path, "/api/webhooks/123456/secret-token")
        XCTAssertEqual(query(sent), ["wait": "true", "thread_id": "777"])
        XCTAssertTrue(sent.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=drawstory-") == true)
    }

    func testDiscordRefusalsAreExplained() async throws {
        let video = try fakeVideo()
        let poster = DiscordPoster(session: StubProtocol.session())
        let target = DiscordTarget(name: "#animation", webhook: "https://discord.com/api/webhooks/123456/secret-token")

        StubProtocol.reset { _, _ in (413, [:], Data()) }
        do {
            _ = try await poster.post(video: video, text: "", target: target)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("too large"), error.localizedDescription)
        }

        StubProtocol.reset { _, _ in (400, [:], json(["message": "Cannot send an empty message", "code": 50006])) }
        do {
            _ = try await poster.post(video: video, text: "", target: target)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Discord answered 400: Cannot send an empty message")
        }

        do {
            _ = try await poster.post(video: video, text: "", target: DiscordTarget(name: "x", webhook: "https://example.org/hook"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PostError, .invalidWebhook)
        }
    }

    // MARK: Bluesky

    func testBlueskyPostFollowsTheVideoServiceSteps() async throws {
        let video = try fakeVideo()
        let blob: [String: Any] = ["$type": "blob", "ref": ["$link": "bafkrei-test"], "mimeType": "video/mp4", "size": 2048]
        nonisolated(unsafe) var statusCalls = 0
        StubProtocol.reset { request, _ in
            switch request.url!.path {
            case "/xrpc/com.atproto.server.createSession":
                return (200, [:], json(["did": "did:plc:abc", "handle": "chris.example", "accessJwt": "ACCESS", "refreshJwt": "REFRESH",
                                        "didDoc": ["service": [["id": "#atproto_pds", "type": "AtprotoPersonalDataServer", "serviceEndpoint": "https://pds.example"]]]]))
            case "/xrpc/com.atproto.server.getServiceAuth":
                return (200, [:], json(["token": "SERVICE"]))
            case "/xrpc/app.bsky.video.uploadVideo":
                return (200, [:], json(["jobId": "job-1", "did": "did:plc:abc", "state": "JOB_STATE_CREATED"]))
            case "/xrpc/app.bsky.video.getJobStatus":
                statusCalls += 1
                let status: [String: Any] = statusCalls < 2 ? ["jobId": "job-1", "state": "JOB_STATE_ENCODING", "progress": 40] : ["jobId": "job-1", "state": "JOB_STATE_COMPLETED", "blob": blob]
                return (200, [:], json(["jobStatus": status]))
            case "/xrpc/com.atproto.repo.createRecord":
                return (200, [:], json(["uri": "at://did:plc:abc/app.bsky.feed.post/3kxyz", "cid": "cid"]))
            default:
                return (404, [:], Data())
            }
        }
        var poster = BlueskyPoster(session: StubProtocol.session())
        poster.pollSeconds = 0.01
        let outcome = try await poster.post(video: video, text: "A cat and a glass", alt: "Drawn cat pushes a glass", width: 1920, height: 1080, account: BlueskyAccount(handle: "@chris.example", appPassword: "abcd-efgh"))
        XCTAssertEqual(outcome.link?.absoluteString, "https://bsky.app/profile/chris.example/post/3kxyz")
        XCTAssertEqual(outcome.message, "Posted as chris.example.")

        let calls = StubProtocol.requests
        XCTAssertEqual(calls.map { $0.request.url!.path }, [
            "/xrpc/com.atproto.server.createSession", "/xrpc/com.atproto.server.getServiceAuth", "/xrpc/app.bsky.video.uploadVideo",
            "/xrpc/app.bsky.video.getJobStatus", "/xrpc/app.bsky.video.getJobStatus", "/xrpc/com.atproto.repo.createRecord"
        ])
        XCTAssertEqual(object(calls[0].body)["identifier"] as? String, "chris.example", "the leading @ is dropped")
        XCTAssertEqual(calls[1].request.url?.host, "pds.example", "the account's own server issues the upload token")
        XCTAssertEqual(query(calls[1].request)["aud"], "did:web:pds.example")
        XCTAssertEqual(query(calls[1].request)["lxm"], "com.atproto.repo.uploadBlob")
        XCTAssertEqual(calls[1].request.value(forHTTPHeaderField: "Authorization"), "Bearer ACCESS")
        XCTAssertEqual(calls[2].request.url?.host, "video.bsky.app")
        XCTAssertEqual(query(calls[2].request), ["did": "did:plc:abc", "name": "Cat and glass.mp4"])
        XCTAssertEqual(calls[2].request.value(forHTTPHeaderField: "Authorization"), "Bearer SERVICE")
        XCTAssertEqual(calls[2].request.value(forHTTPHeaderField: "Content-Type"), "video/mp4")

        let created = object(calls[5].body)
        XCTAssertEqual(created["repo"] as? String, "did:plc:abc")
        XCTAssertEqual(created["collection"] as? String, "app.bsky.feed.post")
        let record = try XCTUnwrap(created["record"] as? [String: Any])
        XCTAssertEqual(record["text"] as? String, "A cat and a glass")
        let embed = try XCTUnwrap(record["embed"] as? [String: Any])
        XCTAssertEqual(embed["$type"] as? String, "app.bsky.embed.video")
        XCTAssertEqual(embed["alt"] as? String, "Drawn cat pushes a glass")
        XCTAssertEqual((embed["aspectRatio"] as? [String: Any])?["width"] as? Int, 1920)
        XCTAssertEqual(((embed["video"] as? [String: Any])?["ref"] as? [String: Any])?["$link"] as? String, "bafkrei-test")
    }

    func testBlueskyProblemsAreReported() async throws {
        let video = try fakeVideo()
        var poster = BlueskyPoster(session: StubProtocol.session())
        poster.pollSeconds = 0.01
        let account = BlueskyAccount(handle: "chris.example", appPassword: "abcd-efgh")

        do {
            _ = try await poster.post(video: video, text: String(repeating: "a", count: 301), alt: "", width: 16, height: 9, account: account)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PostError, .textTooLong(service: "Bluesky", limit: 300, count: 301))
        }
        XCTAssertTrue(StubProtocol.requests.isEmpty || StubProtocol.handler == nil, "nothing is sent when the text is too long")

        StubProtocol.reset { _, _ in (401, [:], json(["error": "AuthenticationRequired", "message": "Invalid identifier or password"])) }
        do {
            _ = try await poster.checkSignIn(account)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Bluesky answered 401: Invalid identifier or password")
        }

        StubProtocol.reset { request, _ in
            switch request.url!.path {
            case "/xrpc/com.atproto.server.createSession": return (200, [:], json(["did": "did:plc:abc", "handle": "chris.example", "accessJwt": "A"]))
            case "/xrpc/com.atproto.server.getServiceAuth": return (200, [:], json(["token": "S"]))
            case "/xrpc/app.bsky.video.uploadVideo": return (200, [:], json(["jobId": "job-2", "state": "JOB_STATE_CREATED"]))
            default: return (200, [:], json(["jobStatus": ["jobId": "job-2", "state": "JOB_STATE_FAILED", "error": "unsupported", "message": "Video is too long"]]))
            }
        }
        do {
            _ = try await poster.post(video: video, text: "x", alt: "", width: 16, height: 9, account: account)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PostError, .processingFailed(service: "Bluesky", detail: "Video is too long"))
        }
        XCTAssertEqual(StubProtocol.requests[1].request.url?.host, "bsky.social", "without a DID document the sign-in server is used")
    }

    // MARK: Google and YouTube

    func testGoogleSignInAddressAndCode() throws {
        let clientID = "1234-abcd.apps.googleusercontent.com"
        XCTAssertEqual(GoogleOAuth.redirectScheme(clientID: " \(clientID)\n"), "com.googleusercontent.apps.1234-abcd")
        XCTAssertNil(GoogleOAuth.redirectScheme(clientID: "1234-abcd"))
        XCTAssertNil(GoogleOAuth.redirectScheme(clientID: "evil/path.apps.googleusercontent.com"))
        // Test vector from RFC 7636, appendix B.
        XCTAssertEqual(GoogleOAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertGreaterThanOrEqual(GoogleOAuth.makeVerifier().count, 43)

        let url = try XCTUnwrap(GoogleOAuth.authorizationURL(clientID: clientID, challenge: "CH", state: "ST"))
        XCTAssertEqual(url.host, "accounts.google.com")
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["client_id"], clientID)
        XCTAssertEqual(items["redirect_uri"], "com.googleusercontent.apps.1234-abcd:/oauth2redirect")
        XCTAssertEqual(items["response_type"], "code")
        XCTAssertEqual(items["scope"], "https://www.googleapis.com/auth/youtube.upload")
        XCTAssertEqual(items["code_challenge_method"], "S256")

        let callback = URL(string: "com.googleusercontent.apps.1234-abcd:/oauth2redirect?state=ST&code=4/0Abc&scope=x")!
        XCTAssertEqual(try GoogleOAuth.code(fromCallback: callback, expectedState: "ST"), "4/0Abc")
        XCTAssertThrowsError(try GoogleOAuth.code(fromCallback: callback, expectedState: "OTHER"), "a code for another request is refused")
        XCTAssertThrowsError(try GoogleOAuth.code(fromCallback: URL(string: "x:/oauth2redirect?error=access_denied&state=ST")!, expectedState: "ST"))
    }

    func testGoogleTokensExchangeAndRefresh() async throws {
        let clientID = "1234-abcd.apps.googleusercontent.com"
        StubProtocol.reset { _, _ in (200, [:], json(["access_token": "AT1", "refresh_token": "RT1", "expires_in": 3599, "token_type": "Bearer"])) }
        let client = GoogleTokenClient(session: StubProtocol.session())
        let tokens = try await client.exchange(code: "4/0Abc+d", clientID: clientID, verifier: "VER")
        XCTAssertEqual(tokens.accessToken, "AT1")
        XCTAssertEqual(tokens.refreshToken, "RT1")
        XCTAssertTrue(tokens.isFresh)
        let form = String(decoding: StubProtocol.requests[0].body, as: UTF8.self)
        XCTAssertTrue(form.contains("grant_type=authorization_code"))
        XCTAssertTrue(form.contains("code=4/0Abc%2Bd") || form.contains("code=4%2F0Abc%2Bd"), form)
        XCTAssertTrue(form.contains("code_verifier=VER"))
        XCTAssertFalse(form.contains("client_secret"))

        StubProtocol.reset { _, _ in (200, [:], json(["access_token": "AT2", "expires_in": 3599])) }
        let refreshed = try await client.refresh(tokens, clientID: clientID)
        XCTAssertEqual(refreshed.accessToken, "AT2")
        XCTAssertEqual(refreshed.refreshToken, "RT1", "the old refresh token is kept when Google sends none")

        StubProtocol.reset { _, _ in (400, [:], json(["error": "invalid_grant", "error_description": "Token has been expired or revoked."])) }
        do {
            _ = try await client.refresh(tokens, clientID: clientID)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Google answered 400: Token has been expired or revoked.")
        }
    }

    func testYouTubeUploadUsesTwoRequests() async throws {
        let video = try fakeVideo(bytes: 4096)
        StubProtocol.reset { request, _ in
            if request.httpMethod == "POST" {
                return (200, ["Location": "https://youtube.googleapis.com/upload/youtube/v3/videos?upload_id=SESSION"], Data())
            }
            return (200, [:], json(["id": "abc123XYZ", "kind": "youtube#video"]))
        }
        let outcome = try await YouTubeUploader(session: StubProtocol.session()).upload(video: video, title: "Cat and glass", description: "Drawn short.", privacy: .unlisted, madeForKids: false, accessToken: "AT1")
        XCTAssertEqual(outcome.link?.absoluteString, "https://youtu.be/abc123XYZ")
        XCTAssertEqual(outcome.message, "Uploaded as unlisted.")

        let start = StubProtocol.requests[0]
        XCTAssertEqual(query(start.request), ["uploadType": "resumable", "part": "snippet,status"])
        XCTAssertEqual(start.request.value(forHTTPHeaderField: "Authorization"), "Bearer AT1")
        XCTAssertEqual(start.request.value(forHTTPHeaderField: "X-Upload-Content-Length"), "4096")
        let metadata = object(start.body)
        XCTAssertEqual((metadata["status"] as? [String: Any])?["privacyStatus"] as? String, "unlisted")
        XCTAssertEqual((metadata["status"] as? [String: Any])?["selfDeclaredMadeForKids"] as? Bool, false)
        XCTAssertEqual((metadata["snippet"] as? [String: Any])?["title"] as? String, "Cat and glass")
        let send = StubProtocol.requests[1].request
        XCTAssertEqual(send.httpMethod, "PUT")
        XCTAssertEqual(query(send)["upload_id"], "SESSION")
    }

    func testYouTubeRefusalIsReported() async throws {
        let video = try fakeVideo()
        StubProtocol.reset { _, _ in (403, [:], json(["error": ["code": 403, "message": "The request cannot be completed because you have exceeded your quota."]])) }
        do {
            _ = try await YouTubeUploader(session: StubProtocol.session()).upload(video: video, title: "T", description: "", privacy: .private, madeForKids: false, accessToken: "AT")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "YouTube answered 403: The request cannot be completed because you have exceeded your quota.")
        }
    }

    // MARK: Helpers

    /// A recording made of stretches of tone (true) and silence (false).
    private func writePattern(to url: URL, parts: [(Bool, Double)]) throws {
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let total = AVAudioFrameCount(parts.reduce(0) { $0 + $1.1 } * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: total)!
        buffer.frameLength = total
        let samples = buffer.floatChannelData![0]
        var position = 0
        for (sound, seconds) in parts {
            let count = Int(seconds * sampleRate)
            for index in 0..<count where position + index < Int(total) {
                samples[position + index] = sound ? Float(sin(2 * Double.pi * 330 * Double(index) / sampleRate) * 0.4) : 0
            }
            position += count
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
