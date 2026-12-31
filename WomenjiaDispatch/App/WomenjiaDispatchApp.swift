import SwiftUI

@main
struct WomenjiaDispatchApp: App {
    @State private var app = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(app)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.calendar, .china)
                .environment(\.timeZone, .china)
                .dynamicTypeSize(app.settings.textSize.value)
                .tint(Theme.blue)
                #if DEBUG
                .preferredColorScheme(Demo.isDark ? .dark : nil)
                #endif
        }
        .onChange(of: scenePhase) { _, phase in
            app.sceneChanged(to: phase)
        }
    }
}
