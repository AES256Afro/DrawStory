import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class ExportPresetTests: XCTestCase {
    private var root: URL!
    private var store: ProjectStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = ProjectStore(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Sizes and bit rates

    func testAPictureIsMadeToFitItsLongerSideAndNeverMadeLarger() {
        func size(_ width: Int, _ height: Int, _ longSide: Int?) -> [Int] {
            let made = ExportPreset(longSide: longSide).size(for: (width, height))
            return [made.width, made.height]
        }
        XCTAssertEqual(size(1920, 1080, nil), [1920, 1080])
        XCTAssertEqual(size(1920, 1080, 1280), [1280, 720])
        XCTAssertEqual(size(1920, 1080, 960), [960, 540])
        XCTAssertEqual(size(1080, 1920, 1280), [720, 1280], "a tall video is measured along its height")
        XCTAssertEqual(size(1080, 1080, 640), [640, 640])
        XCTAssertEqual(size(1080, 1080, 1280), [1080, 1080], "a picture is never made larger")
        XCTAssertEqual(size(1920, 1080, 1920), [1920, 1080])
        let odd = size(1000, 562, 333)
        XCTAssertEqual(odd.map { $0 % 2 }, [0, 0], "both sides are even, as H.264 needs")
    }

    func testHighQualityIsWhatEveryVideoHadAndTheOthersFollowThePictureSize() {
        XCTAssertEqual(ExportQuality.high.bitrate(width: 1920, height: 1080), VideoExporter.fullBitrate)
        XCTAssertEqual(ExportQuality.high.bitrate(width: 640, height: 360), VideoExporter.fullBitrate)
        XCTAssertEqual(ExportQuality.medium.bitrate(width: 1920, height: 1080), 3_000_000)
        XCTAssertEqual(ExportQuality.low.bitrate(width: 1920, height: 1080), 1_500_000)
        XCTAssertEqual(ExportQuality.medium.bitrate(width: 1280, height: 720), 1_333_333)
        XCTAssertEqual(ExportQuality.medium.bitrate(width: 3840, height: 2160), 3_000_000, "a larger picture gets no more than the full amount")
        XCTAssertEqual(ExportQuality.low.bitrate(width: 160, height: 90), 200_000, "a tiny picture still gets enough to be a picture")
    }

    func testEachPlaceStartsWithItsOwnPreset() {
        XCTAssertEqual(ExportTarget.files.usual, ExportPreset(longSide: nil, quality: .high, megabytes: nil))
        XCTAssertEqual(ExportTarget.youtube.usual, ExportTarget.files.usual)
        XCTAssertEqual(ExportTarget.discord.usual, ExportPreset(longSide: 1280, quality: .medium, megabytes: 8))
        XCTAssertEqual(ExportTarget.discord.usual.maxBytes, 8_000_000)
        XCTAssertEqual(ExportTarget.bluesky.usual.megabytes, 50)
        XCTAssertEqual(ExportTarget.x.usual, ExportTarget.bluesky.usual)
        XCTAssertNil(ExportPreset().maxBytes)
        for target in ExportTarget.allCases {
            XCTAssertTrue(ExportPreset.longSides.contains(target.usual.longSide), "\(target.label)'s size is one that can be picked")
            XCTAssertTrue(ExportPreset.limits.contains(target.usual.megabytes), "\(target.label)'s limit is one that can be picked")
        }
    }

    func testAPresetComesBackAsItWasWritten() throws {
        let preset = ExportPreset(longSide: 960, quality: .low, megabytes: 20)
        XCTAssertEqual(try JSONDecoder().decode(ExportPreset.self, from: JSONEncoder().encode(preset)), preset)
        XCTAssertEqual(try JSONDecoder().decode(ExportPreset.self, from: JSONEncoder().encode(ExportPreset())), ExportPreset())
    }

    // MARK: In the video

    func testAVideoMadeForASmallerSizeHasThatManyPixelsInTheSameShape() async throws {
        let project = try busyProject()
        let output = root.appendingPathComponent("small.mp4")
        let made = try await VideoExporter(shape: .asDrawn, preset: ExportPreset(longSide: 640)).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [640, 360])
        let track = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(track.first).load(.naturalSize)
        XCTAssertEqual([Int(size.width), Int(size.height)], [640, 360])
        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        XCTAssertEqual(duration, 2, accuracy: 0.15, "the size does not change the length")
    }

    func testASquareVideoWithBandsKeepsItsShapeWhenMadeSmaller() async throws {
        var project = try busyProject()
        project.shape = .squareBands
        project = try store.save(project)
        let output = root.appendingPathComponent("square.mp4")
        let made = try await VideoExporter(shape: project.shape, preset: ExportPreset(longSide: 640)).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [640, 640])
    }

    func testLowerQualityMakesASmallerFileOfTheSamePicture() async throws {
        let project = try busyProject()
        let high = try await VideoExporter(shape: .asDrawn, preset: ExportPreset(longSide: 960, quality: .high)).export(project: project, store: store, to: root.appendingPathComponent("high.mp4"))
        let low = try await VideoExporter(shape: .asDrawn, preset: ExportPreset(longSide: 960, quality: .low)).export(project: project, store: store, to: root.appendingPathComponent("low.mp4"))
        XCTAssertEqual([low.width, low.height], [high.width, high.height])
        XCTAssertLessThan(Double(low.bytes), Double(high.bytes) * 0.6, "low quality is well under high for a busy picture")
    }

    func testASizeLimitInAPresetIsKept() async throws {
        let project = try busyProject()
        let preset = ExportPreset(longSide: 1280, quality: .medium, megabytes: 1)
        let made = try await VideoExporter(shape: .asDrawn, preset: preset).export(project: project, store: store, to: root.appendingPathComponent("limited.mp4"))
        XCTAssertLessThanOrEqual(made.bytes, 1_000_000)
        XCTAssertLessThanOrEqual(max(made.width, made.height), 1280)
    }

    // MARK: Helpers

    /// One panel of two seconds that zooms over a photo of colored blobs, which costs the encoder many bits.
    private func busyProject() throws -> StoryProject {
        var panel = Panel(stillDuration: 2)
        panel.motion = .zoomIn
        panel.frames[0].photo = .picture
        let project = try store.save(StoryProject(title: "Busy", panels: [panel]))
        let width = 96
        let height = 54
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<(width * height) {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            bytes[index * 4] = UInt8(truncatingIfNeeded: state >> 33)
            bytes[index * 4 + 1] = UInt8(truncatingIfNeeded: state >> 41)
            bytes[index * 4 + 2] = UInt8(truncatingIfNeeded: state >> 49)
        }
        let image = bytes.withUnsafeMutableBytes { raw -> CGImage in
            let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            return context.makeImage()!
        }
        let url = store.photoURL(project: project.id, frame: panel.frames[0].id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return project
    }
}
