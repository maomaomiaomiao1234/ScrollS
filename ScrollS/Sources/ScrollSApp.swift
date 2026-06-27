import SwiftUI

@main
struct ScrollSApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(AppColor.accent)
        }
        #if os(macOS)
        .windowStyle(.titleBar)
        .windowResizability(.contentMinSize)
        #endif
    }
}
