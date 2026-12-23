import AVFoundation
import SwiftUI
import UIKit

/// A live camera view for stop motion: the picture of the frame before shows faintly over it, so the next shot lines up.
struct StopMotionCamera: View {
    /// Width divided by height of the project's picture (16:9 or 9:16).
    var aspect: CGFloat
    /// The frame before as the video shows it. nil when there is none yet. The caller passes a new one after each photo.
    var previous: UIImage?
    /// Called on the main actor with each photo. The view stays open for the next one.
    var onPhoto: (UIImage) -> Void
    var onDone: () -> Void

    /// True when this device has a camera the view can use.
    static var isAvailable: Bool {
        CameraSession.findDevice() != nil
    }

    private enum OnionSkin: String, CaseIterable {
        case off = "Off"
        case faint = "Faint"
        case half = "Half"

        var opacity: Double {
            switch self {
            case .off: return 0
            case .faint: return 0.3
            case .half: return 0.5
            }
        }
    }

    // An ObservableObject, where the app's models are @Observable: @StateObject builds it once, and @State would
    // build a new capture session each time the caller passes a new `previous`.
    @StateObject private var camera = CameraSession()
    @State private var skin = OnionSkin.faint
    @State private var count = 0
    @State private var problem: String?
    @State private var pause: String?
    @State private var leaving = false
    @State private var closed = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch camera.state {
            case .checking:
                message(nil)
            case .ready:
                VStack(spacing: 0) {
                    box
                    controls
                }
            case .denied:
                message("The camera is turned off for DrawStory.", settings: true)
            case .noCamera:
                message("This device has no camera.")
            case .failed:
                message("The camera could not be started.")
            }
        }
        .onAppear {
            // A caller may put the same view back on screen after Done. That is a new visit, not a closed one.
            count = 0
            problem = nil
            pause = nil
            leaving = false
            closed = false
            camera.open()
        }
        .onDisappear { camera.stop() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: camera.session).receive(on: DispatchQueue.main)) { notification in
            pause = Self.pauseText(notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification, object: camera.session).receive(on: DispatchQueue.main)) { _ in
            pause = nil
        }
    }

    private var box: some View {
        Color.black
            .aspectRatio(aspect, contentMode: .fit)
            .overlay { CameraPreview(camera: camera) }
            .overlay {
                if let previous, skin.opacity > 0 {
                    Image(uiImage: previous)
                        .resizable()
                        .scaledToFill()
                        .opacity(skin.opacity)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
            .overlay(alignment: .bottom) {
                if let note {
                    Text(note)
                        .font(.brand(15))
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black)
                        .padding(12)
                }
            }
            // A dark scene runs into the black ground without it, and the edge of the box is the edge of the frame.
            .overlay(Rectangle().strokeBorder(Theme.mute, lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Camera")
            .accessibilityValue(note ?? "")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
    }

    // The end of an interruption is not announced when the session is stopped in between, so a camera that
    // runs overrules whatever was last heard about a pause.
    private var note: String? {
        (camera.isLive ? nil : pause) ?? problem
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) {
                HStack {
                    if previous != nil { skinChoice }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // A fixed width: a button that stretches takes a third of the row first and, in a window
                // that only just fits the row, pushes the count and Done past the edge.
                shutter
                    .frame(width: 280)
                closing
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: 12) {
                HStack(alignment: .bottom, spacing: 12) {
                    if previous != nil { skinChoice }
                    Spacer(minLength: 0)
                    closing
                }
                shutter
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .disabled(closed)
    }

    private var skinChoice: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Not a SectionLabel: that one is drawn in Theme.mute, which does not read on black.
            Text("Frame before")
                .textCase(.uppercase)
                .font(.brand(12, .bold))
                .foregroundStyle(Theme.line)
            HStack(spacing: 6) {
                ForEach(OnionSkin.allCases, id: \.self) { choice in
                    // On black the chosen one is the white button. The app's usual dark fill for a chosen
                    // button would be the one that disappears here.
                    Button(choice.rawValue) { skin = choice }
                        .buttonStyle(FlatButtonStyle(kind: skin == choice ? .plain : .dark))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                        .accessibilityAddTraits(skin == choice ? .isSelected : [])
                }
            }
        }
        .fixedSize()
    }

    private var shutter: some View {
        Button("Take photo", action: take)
            .buttonStyle(FlatButtonStyle(kind: .accent, height: 64, fontSize: 17, fill: true))
            .disabled(!camera.isLive || camera.isTaking || leaving)
    }

    private var closing: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(countText)
                .font(.brand(13))
                .foregroundStyle(Theme.line)
            Button("Done", action: done)
                .buttonStyle(FlatButtonStyle())
        }
        .fixedSize()
    }

    private var countText: String {
        switch count {
        case 0: return "No photos yet"
        case 1: return "1 photo taken"
        default: return "\(count) photos taken"
        }
    }

    private func message(_ text: String?, settings: Bool = false) -> some View {
        VStack(spacing: 14) {
            if let text {
                Text(text)
                    .font(.brand(17, .semibold))
                    .foregroundStyle(Color.white)
            }
            if settings {
                // Settings does not always open on the app's own page.
                Text("Turn on Camera in Settings. If Settings opens somewhere else: Apps, DrawStory, Camera.")
                    .font(.brand(13))
                    .foregroundStyle(Theme.line)
            }
            HStack(spacing: 8) {
                if settings, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                        .buttonStyle(FlatButtonStyle(kind: .accent, height: 52, fontSize: 15))
                }
                Button("Done", action: close)
                    .buttonStyle(FlatButtonStyle(height: 52, fontSize: 15))
            }
            .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 460)
        .padding(24)
    }

    private static func pauseText(_ notification: Notification) -> String {
        let raw = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
        switch raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)) {
        case .videoDeviceNotAvailableWithMultipleForegroundApps:
            return "The camera is paused. It only runs while DrawStory has the whole screen."
        case .videoDeviceInUseByAnotherClient:
            return "The camera is paused. Another app is using it."
        default:
            return "The camera is paused."
        }
    }

    private func take() {
        problem = nil
        camera.take { image in
            if let image {
                count += 1
                onPhoto(image)
            } else {
                problem = "That photo could not be taken. Try again."
            }
            if leaving { close() }
        }
    }

    // A photo that is still on its way when Done is tapped belongs in the project, so the view waits for it.
    // A second tap closes at once, in case the camera never answers.
    private func done() {
        if camera.isTaking && !leaving {
            leaving = true
        } else {
            close()
        }
    }

    private func close() {
        guard !closed else { return }
        closed = true
        camera.stop()
        onDone()
    }
}

private struct CameraPreview: UIViewRepresentable {
    let camera: CameraSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.camera = camera
        view.previewLayer.videoGravity = .resizeAspectFill
        // Scaled to fill, the video is larger than the layer and is drawn past its edges unless the view clips.
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

private final class PreviewView: UIView {
    weak var camera: CameraSession?

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    // The rotation coordinator reads which way the interface is turned through the layer's window, and gives
    // 0 degrees for a layer that is in none. So the camera starts from here and not when the view is made.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            camera?.show(in: previewLayer)
        }
    }
}

/// The capture session behind `StopMotionCamera`.
///
/// Starting and stopping a session blocks for a noticeable time, so the session is set up, started, stopped and
/// asked for a photo only on `queue`, and `configured` belongs to that queue. Everything else here (the published
/// values, the preview layer and its connection, the rotation coordinator, `pending`) belongs to the main thread.
/// That split is what `@unchecked Sendable` stands for.
private final class CameraSession: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    enum State { case checking, ready, denied, noCamera, failed }

    @Published private(set) var state = State.checking
    @Published private(set) var isLive = false
    @Published private(set) var isTaking = false

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "com.drawstory.app.camera")
    private var configured = false
    private var device: AVCaptureDevice?
    private var wanted = false
    private weak var layer: AVCaptureVideoPreviewLayer?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?
    private var runningWatch: NSKeyValueObservation?
    private var pending: (id: Int64, done: (UIImage?) -> Void)?

    override init() {
        super.init()
        // The session also stops and starts on its own (another app takes the camera, the app goes to the
        // background), so the button follows what the session reports and not what this class last asked for.
        runningWatch = session.observe(\.isRunning, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLive = self.session.isRunning
            }
        }
    }

    static func findDevice() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video)
    }

    func open() {
        wanted = true
        guard let device = Self.findDevice() else {
            state = .noCamera
            return
        }
        self.device = device
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            state = .ready
            start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.state = granted ? .ready : .denied
                    self.start()
                }
            }
        default:
            state = .denied
        }
    }

    func show(in layer: AVCaptureVideoPreviewLayer) {
        self.layer = layer
        if layer.session !== session {
            layer.session = session
        }
        start()
    }

    private func start() {
        guard wanted, state == .ready, let device, let layer else { return }
        queue.async {
            guard self.configure(device) else {
                DispatchQueue.main.async { self.state = .failed }
                return
            }
            DispatchQueue.main.async {
                // A stop that came in while the session was being set up must win, or the camera would run on
                // behind a closed view.
                guard self.wanted else { return }
                self.follow(device, in: layer)
                self.queue.async { self.session.startRunning() }
            }
        }
    }

    func stop() {
        wanted = false
        pending = nil
        isTaking = false
        rotationWatch = nil
        rotation = nil
        // Asked of every session that was set up, not only of a running one: a session that another app has
        // interrupted starts again by itself unless it is told to stop.
        queue.async {
            if self.configured {
                self.session.stopRunning()
            }
        }
    }

    func take(_ done: @escaping (UIImage?) -> Void) {
        guard pending == nil else { return }
        let settings = AVCapturePhotoSettings()
        settings.photoQualityPrioritization = .balanced
        let id = settings.uniqueID
        pending = (id, done)
        isTaking = true
        // The photo is turned by the angle the preview has, not by the coordinator's angle for captures. The
        // two differ when the interface is not turned the way the iPad is held (rotation lock, or lying flat
        // over a table), and then only the preview's angle gives the picture the box showed, the one the frame
        // before was lined up against.
        let angle = layer?.connection?.videoRotationAngle ?? 0
        queue.async {
            // capturePhoto throws when the output has no live connection, as in the moment after an interruption.
            guard self.session.isRunning, let connection = self.output.connection(with: .video), connection.isEnabled, connection.isActive else {
                DispatchQueue.main.async { self.finish(id, nil) }
                return
            }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configure(_ device: AVCaptureDevice) -> Bool {
        if configured { return true }
        guard let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        // Asked once the camera is attached: before that the session answers for no camera at all, and a camera
        // without the photo preset (one plugged into a Mac) would then be refused as an input.
        if session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo
        }
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .balanced
        unmirror(output.connection(with: .video))
        configured = true
        return true
    }

    private func follow(_ device: AVCaptureDevice, in layer: AVCaptureVideoPreviewLayer) {
        unmirror(layer.connection)
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotation = coordinator
        rotationWatch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak layer] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            guard let connection = layer?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    // A front camera's preview is mirrored by default and its photo is not, and the photo of the frame before
    // would then lie flipped over the live picture. Both are set the same way so that they cannot drift apart.
    private func unmirror(_ connection: AVCaptureConnection?) {
        guard let connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
    }

    private func finish(_ id: Int64, _ image: UIImage?) {
        guard let pending, pending.id == id else { return }
        self.pending = nil
        isTaking = false
        pending.done(image)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else { return }
        let id = photo.resolvedSettings.uniqueID
        DispatchQueue.main.async { self.finish(id, image) }
    }

    // The last call of every capture, with or without a photo. One that delivered its photo has nothing pending
    // any more, so this only ever reports the capture that failed.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let id = resolvedSettings.uniqueID
        DispatchQueue.main.async { self.finish(id, nil) }
    }
}
