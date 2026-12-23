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
    /// The project to back up into the folder being chosen. nil means the folder is a backup to open.
    @State private var backupSource: StoryProject?
    /// True when the folder being picked is for a backup of the shared library.
    @State private var backingUpLibrary = false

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
                            .font(.brand(12))
                            .foregroundStyle(Theme.mute)
                        if !app.projects.isEmpty {
                            SectionLabel("Projects").padding(.top, 8)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                                ForEach(app.projects) { project in
                                    ProjectCard(project: project, store: app.store, open: { app.open(project) }, backUp: {
                                        backupSource = project
                                        backingUpLibrary = false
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
            "Delete \"\(pendingDelete?.title ?? "")\" with all its panels and voices? Videos already exported stay in Exports.",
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
            if backingUpLibrary {
                app.backUpLibrary(into: folder)
            } else if let project = backupSource {
                app.backUp(project, into: folder)
            } else {
                app.restoreBackup(from: folder)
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
                        .font(.brand(15, .bold))
                        .foregroundStyle(Theme.ink)
                    Text(template.detail)
                        .font(.brand(12))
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
                    .font(.brand(16, .bold))
                    .foregroundStyle(Theme.ink)
                SectionLabel("Drawing hand")
                HStack(spacing: 6) {
                    Button("Right-handed") { settings.setLeftHanded(false) }
                        .buttonStyle(FlatButtonStyle(kind: settings.leftHanded ? .plain : .dark, fontSize: 13, fill: true))
                    Button("Left-handed") { settings.setLeftHanded(true) }
                        .buttonStyle(FlatButtonStyle(kind: settings.leftHanded ? .dark : .plain, fontSize: 13, fill: true))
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
                    .font(.brand(12))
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
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Recording").padding(.top, 4)
                CheckBox(isOn: settings.countIn, label: "Count 3, 2, 1 before a voice recording") {
                    settings.setCountIn(!settings.countIn)
                }
                CheckBox(isOn: settings.reduceNoise, label: "Reduce background noise in voices") {
                    settings.setReduceNoise(!settings.reduceNoise)
                }
                Text("Uses the iPad's own voice processing: it takes out steady noise such as a fan, and echo. Sound effects in Mix are always recorded as they are.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Files").padding(.top, 4)
                Text("Projects and exported videos are in the Files app under \(AppModel.filesLocation).")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Backups").padding(.top, 4)
                Text("\"Back up\" on a project copies its folder to a place you pick in Files: iCloud Drive, another app's storage such as Google Drive, or a server you have added there. The copy is plain files: the drawings, pictures and sounds.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Back up the library") {
                    backupSource = nil
                    backingUpLibrary = true
                    choosingFolder = true
                }
                .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                Text(verbatim: "The library is the stamps and sounds shared by all projects: \(app.library.index.stamps.count) \(app.library.index.stamps.count == 1 ? "stamp" : "stamps") and \(app.library.index.sounds.count) \(app.library.index.sounds.count == 1 ? "sound" : "sounds") now. A project backup already holds the stamps and sounds that project uses.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open a backup") {
                    backupSource = nil
                    backingUpLibrary = false
                    choosingFolder = true
                }
                .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                Text("Pick the backup's folder. A project backup is added to the projects, a library backup adds its stamps and sounds; nothing here is replaced.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }

    private var diagramDrawing: some View {
        Text("drawing")
            .font(.brand(11))
            .foregroundStyle(Theme.mute)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
    }

    private var diagramControls: some View {
        Text("controls")
            .font(.brand(11))
            .foregroundStyle(Color.white)
            .frame(width: 76)
            .frame(maxHeight: .infinity)
            .background(Theme.ink)
    }
}

/// A small line drawing of what a template starts with.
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
                            .font(.brand(15, .bold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(detail)
                            .font(.brand(12))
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
                        .font(.brand(13, .semibold))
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
                        .font(.brand(13, .semibold))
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
            guard let first = project.panels.first?.frames.first else { return }
            let drawn = UIImage(contentsOfFile: store.imageURL(project: project.id, panel: first.id).path)
            let photo = first.photo == .picture ? UIImage(contentsOfFile: store.photoURL(project: project.id, frame: first.id).path) : nil
            thumbnail = (photo ?? drawn)?.preparingThumbnail(of: CGSize(width: 640, height: 640))
        }
    }

    private var detail: String {
        let count = project.panels.count
        return "\(count) \(count == 1 ? "panel" : "panels"), \(TimeText.short(project.totalDuration))"
    }
}
