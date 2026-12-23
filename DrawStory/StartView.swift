import DrawStoryCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// New projects from templates, the projects on this iPad, and the settings that hold for all of them.
struct StartView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @State private var pendingDelete: StoryProject?
    @State private var choosingFolder = false
    /// What the folder being picked in Files is for.
    @State private var folderUse: FolderUse = .openBackup

    enum FolderUse {
        case backUp(StoryProject)
        case backUpLibrary
        case openBackup
        case sync
    }

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 14, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Mark")
                    .resizable()
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                // The wordmark: lower case, set tight, "draw" heavy and "story" light.
                (Text("draw").font(.brand(21, .bold)) + Text("story").font(.brand(21, .regular)))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("DrawStory")
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 52)
            .background(Color.white)
            Divider()
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("New project")
                            .font(.brand(20, .bold))
                            .foregroundStyle(Theme.ink)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(ProjectTemplate.allCases, id: \.self) { template in
                                templateCard(template)
                            }
                        }
                        Text("A template only sets the shape, the number of panels and the timing. All of it can be changed later.")
                            .font(.brand(14))
                            .foregroundStyle(Theme.mute)
                        if !app.projects.isEmpty {
                            HStack(alignment: .center, spacing: 10) {
                                SectionLabel("Projects")
                                Spacer(minLength: 8)
                                if app.sync.isOn {
                                    syncLine
                                }
                            }
                            .padding(.top, 8)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                                ForEach(app.projects) { project in
                                    ProjectCard(project: project, store: app.store, open: { app.open(project) }, backUp: {
                                        folderUse = .backUp(project)
                                        choosingFolder = true
                                    }, delete: { pendingDelete = project })
                                }
                            }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                settingsPanel.frame(width: 300)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .confirmationDialog(
            "Delete \"\(pendingDelete?.title ?? "")\" with all its panels and voices? Videos already exported stay where they are." + (app.sync.isOn ? " In the sync folder it is moved to Removed and kept there. Another iPad keeps its copy until it is deleted there too." : ""),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete project", role: .destructive) {
                if let project = pendingDelete { app.delete(project) }
                pendingDelete = nil
            }
            Button("Keep it", role: .cancel) { pendingDelete = nil }
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get() else { return }
            switch folderUse {
            case .backUp(let project): app.backUp(project, into: folder)
            case .backUpLibrary: app.backUpLibrary(into: folder)
            case .openBackup: app.restoreBackup(from: folder)
            case .sync: app.sync.choose(folder)
            }
        }
    }

    private func templateCard(_ template: ProjectTemplate) -> some View {
        Button { app.newProject(template: template) } label: {
            VStack(alignment: .leading, spacing: 0) {
                TemplateDiagram(template: template)
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .background(Theme.ground)
                Divider()
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.name)
                        .font(.brand(16, .bold))
                        .foregroundStyle(Theme.ink)
                    Text(template.detail)
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New project: \(template.name). \(template.detail)")
    }

    private var settingsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Settings")
                    .font(.brand(17, .bold))
                    .foregroundStyle(Theme.ink)
                WorkSettings()

                SectionLabel("Files").padding(.top, 4)
                Text("Projects are in the Files app under \(AppModel.filesLocation). Exported files go to \(app.exportPlace.text); Options next to Files on the Export screen changes that.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                syncSection

                SectionLabel("Backups").padding(.top, 4)
                Text("\"Back up\" on a project copies its folder to a place you pick in Files: iCloud Drive, another app's storage such as Google Drive, or a server you have added there. The copy is plain files: the drawings, pictures and sounds.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Back up the library") {
                    folderUse = .backUpLibrary
                    choosingFolder = true
                }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                Text(verbatim: "The library is the stamps and sounds shared by all projects: \(app.library.index.stamps.count) \(app.library.index.stamps.count == 1 ? "stamp" : "stamps") and \(app.library.index.sounds.count) \(app.library.index.sounds.count == 1 ? "sound" : "sounds") now. A project backup already holds the stamps and sounds that project uses.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open a backup") {
                    folderUse = .openBackup
                    choosingFolder = true
                }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                Text("Pick the backup's folder. A project backup is added to the projects, a library backup adds its stamps and sounds; nothing here is replaced.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }

    @ViewBuilder private var syncSection: some View {
        let sync = app.sync
        SectionLabel("Sync").padding(.top, 4)
        if sync.isOn {
            Text(verbatim: "Kept the same as the folder \"\(sync.folderName ?? "")\": projects and the library.")
                .font(.brand(15, .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            syncStatus
            HStack(spacing: 6) {
                Button { sync.syncNow() } label: { Text("Sync now").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, fontSize: 15, fill: true))
                    .disabled(sync.isRunning)
                Button { sync.stop() } label: { Text("Stop syncing").fixedSize() }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            }
            Text("It runs when the app opens, after you close a project, and when you press Sync now. On another iPad, choose the same folder. Stop syncing leaves the files in the folder and on this iPad.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            if case .failed(let reason) = sync.status {
                Text(reason)
                    .font(.brand(14))
                    .foregroundStyle(Theme.attention)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Pick one folder and the app keeps your projects and the library the same there. A folder in iCloud Drive brings them to your other iPad. A folder of another app, such as Google Drive, or a server added in Files works too.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            Button("Choose a sync folder") {
                folderUse = .sync
                choosingFolder = true
            }
            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            SyncHelp()
        }
    }

    /// The state of the sync next to the project list, where it is seen without scrolling the settings.
    @ViewBuilder private var syncLine: some View {
        let sync = app.sync
        switch sync.status {
        case .running(let step):
            ProgressView()
            Text(verbatim: "Syncing: \(step)")
                .font(.brand(14))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        case .failed:
            Text("The last sync did not finish. The reason is under Sync in the settings.")
                .font(.brand(14))
                .foregroundStyle(Theme.attention)
                .lineLimit(1)
        case .idle, .off:
            Text(verbatim: sync.lastRun.map { "Synced \($0.formatted(date: .omitted, time: .shortened))" } ?? "Not synced yet")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .lineLimit(1)
        }
        Button { sync.syncNow() } label: { Text("Sync now").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
            .disabled(sync.isRunning)
    }

    @ViewBuilder private var syncStatus: some View {
        let sync = app.sync
        switch sync.status {
        case .running(let step):
            HStack(spacing: 8) {
                ProgressView()
                Text(step)
                    .font(.brand(14))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let reason):
            Text(verbatim: "The last sync did not finish: \(reason)")
                .font(.brand(14))
                .foregroundStyle(Theme.attention)
                .fixedSize(horizontal: false, vertical: true)
        case .idle, .off:
            if let last = sync.lastRun {
                Text(verbatim: "Last synced \(last.formatted(date: .abbreviated, time: .shortened)). \(sync.lastSummary ?? "")")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Not synced yet.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
            }
        }
        ForEach(sync.warnings, id: \.self) { warning in
            Text(warning)
                .font(.brand(14))
                .foregroundStyle(Theme.attention)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small line drawing of what a template starts with.
/// The settings that apply while drawing and recording: drawing hand, touch, and what a voice recording does.
/// Shown on the Start screen and, from inside a project, behind the Settings button.
struct WorkSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Drawing hand")
            HStack(spacing: 6) {
                Button("Right-handed") { settings.setLeftHanded(false) }
                    .buttonStyle(FlatButtonStyle(kind: settings.leftHanded ? .plain : .dark, fontSize: 15, fill: true))
                Button("Left-handed") { settings.setLeftHanded(true) }
                    .buttonStyle(FlatButtonStyle(kind: settings.leftHanded ? .dark : .plain, fontSize: 15, fill: true))
            }
            HStack(spacing: 4) {
                if settings.leftHanded {
                    diagramControls
                    diagramDrawing
                } else {
                    diagramDrawing
                    diagramControls
                }
            }
            .frame(height: 76)
            .padding(6)
            .background(Theme.ground)
            .accessibilityLabel(settings.leftHanded ? "Controls on the left, drawing on the right" : "Drawing on the left, controls on the right")
            Text(settings.leftHanded ? "The controls sit on the left, clear of a left hand that is drawing." : "The controls sit on the right.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            SectionLabel("Touch").padding(.top, 4)
            CheckBox(isOn: settings.tapToUndo, label: "Two-finger tap undoes, three-finger tap redoes") {
                settings.setTapToUndo(!settings.tapToUndo)
            }
            CheckBox(isOn: settings.pencilOnly, label: "Only the Apple Pencil draws") {
                settings.setPencilOnly(!settings.pencilOnly)
            }
            Text("With this on, a finger leaves no marks. Leave it off to draw without a Pencil.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            SectionLabel("Recording").padding(.top, 4)
            CheckBox(isOn: settings.countIn, label: "Count 3, 2, 1 before a voice recording") {
                settings.setCountIn(!settings.countIn)
            }
            CheckBox(isOn: settings.reduceNoise, label: "Reduce background noise in voices") {
                settings.setReduceNoise(!settings.reduceNoise)
            }
            Text("Uses the iPad's own voice processing while a voice is recorded: it takes out steady noise such as a fan, and echo. A new take also starts with \"Take out background noise\" ticked, which each panel can untick. Sound effects in Play and mix are always recorded as they are.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var diagramDrawing: some View {
        Text("drawing")
            .font(.brand(13))
            .foregroundStyle(Theme.mute)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
    }

    private var diagramControls: some View {
        Text("controls")
            .font(.brand(13))
            .foregroundStyle(Color.white)
            .frame(width: 76)
            .frame(maxHeight: .infinity)
            .background(Theme.ink)
    }
}

private struct TemplateDiagram: View {
    let template: ProjectTemplate

    var body: some View {
        Canvas { context, size in
            let ink = GraphicsContext.Shading.color(Theme.ink)
            func box(_ rect: CGRect) {
                context.fill(Path(rect), with: .color(.white))
                context.stroke(Path(rect), with: ink, lineWidth: 1.5)
            }
            let wide = CGRect(x: size.width / 2 - 56, y: size.height / 2 - 31.5, width: 112, height: 63)
            switch template {
            case .blank:
                box(wide)
            case .fourPanels:
                let w = (wide.width - 6) / 2
                let h = (wide.height - 6) / 2
                for row in 0..<2 {
                    for column in 0..<2 {
                        box(CGRect(x: wide.minX + CGFloat(column) * (w + 6), y: wide.minY + CGFloat(row) * (h + 6), width: w, height: h))
                    }
                }
            case .tallShort:
                box(CGRect(x: size.width / 2 - 20, y: size.height / 2 - 35.5, width: 40, height: 71))
            case .stopMotion:
                box(wide)
                let lens = CGRect(x: wide.midX - 14, y: wide.midY - 14, width: 28, height: 28)
                context.stroke(Path(ellipseIn: lens), with: ink, lineWidth: 1.5)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ProjectCard: View {
    let project: StoryProject
    let store: ProjectStore
    let open: () -> Void
    let backUp: () -> Void
    let delete: () -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.white
                        .frame(height: 124)
                        .overlay {
                            if let thumbnail {
                                Image(uiImage: thumbnail).resizable().scaledToFit()
                            }
                        }
                    Divider()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.title)
                            .font(.brand(16, .bold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(detail)
                            .font(.brand(14))
                            .foregroundStyle(Theme.mute)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(project.title)")
            Divider()
            HStack(spacing: 0) {
                Button(action: backUp) {
                    Text("Back up")
                        .font(.brand(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back up \(project.title)")
                Divider().frame(height: 44)
                Button(action: delete) {
                    Text("Delete")
                        .font(.brand(15, .semibold))
                        .foregroundStyle(Theme.mute)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(project.title)")
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: project.updatedAt) {
            // The first panel as the video shows it: photo, drawing, cut-outs, text and bubbles.
            guard let picture = try? StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false) else {
                thumbnail = nil
                return
            }
            thumbnail = UIImage(cgImage: picture).preparingThumbnail(of: CGSize(width: 640, height: 640))
        }
    }

    private var detail: String {
        let count = project.panels.count
        return "\(count) \(count == 1 ? "panel" : "panels"), \(TimeText.short(project.totalDuration))"
    }
}

/// Where each kind of sync folder is set up, with the path through the iPad's own screens and Apple's page for it.
struct SyncHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            entry(
                "iCloud Drive has to be on: Settings, your name, iCloud, Drive, Sync this iPad",
                "https://support.apple.com/guide/ipad/set-up-iclouddrive-ipad847732d1/ipados"
            )
            entry(
                "Another app's storage has to be turned on in Files: Files, Browse, the More button, Edit, then the app's switch",
                "https://support.apple.com/en-us/102238"
            )
            entry(
                "A server has to be added in Files: Files, the More button, Connect to Server",
                "https://support.apple.com/guide/ipad/transfer-files-ipad-a-storage-device-server-ipad8139864c/ipados"
            )
        }
    }

    @ViewBuilder private func entry(_ title: String, _ address: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                Text(title)
                    .font(.brand(14, .semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
    }
}
