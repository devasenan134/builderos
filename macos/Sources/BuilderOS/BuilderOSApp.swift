import SwiftUI

@main
struct BuilderOSApp: App {
    @State private var model = AppModel()
    @State private var updater = Updater()

    init() {
        // Started from the terminal (swift run / bare binary): behave like a normal app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("BuilderOS") {
            RootView()
                .environment(model)
                .environment(updater)
                .frame(minWidth: 1100, minHeight: 720)
                .onAppear { Harness.startIfRequested(model: model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 880)
        .commands {
            // No "New Window": one window. ⌘N is the New task button's shortcut.
            CommandGroup(replacing: .newItem) {}
        }
    }
}
