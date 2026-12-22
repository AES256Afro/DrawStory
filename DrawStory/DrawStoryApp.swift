import SwiftUI

@main
struct DrawStoryApp: App {
    @State private var model = AppModel()
    @State private var accounts = AccountsModel()
    @State private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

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
        .alert("DrawStory", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
