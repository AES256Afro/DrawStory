import SwiftUI

@main
struct DrawStoryApp: App {
    @State private var model = AppModel()
    @State private var accounts = AccountsModel()
    @State private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BrandFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(accounts)
                .environment(settings)
                .environment(model.library)
                .preferredColorScheme(.light)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.editor?.pause()
            } else if model.editor == nil {
                // Coming back to the app is when another device's changes are most likely waiting in the folder.
                model.sync.syncIfDue()
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let editor = model.editor {
                ProjectView(editor: editor)
                    .id(editor.id)
            } else {
                StartView()
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .alert("DrawStory", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }
}
