import SwiftUI

// MJR Files — UI macOS native (konsep A: Mac klasik terang).
// Engine bersama (Store/Remote/AIProviders/BrowserEngine/
// ForwardEngine/AgentDesktop) tinggal di modul yang sama;
// file-file Mac* di folder ini hanya UI AppKit/SwiftUI macOS.
@main
struct MJRFilesMacApp: App {
    @StateObject private var store = Store()
    @StateObject private var appState = MacAppState()
    @StateObject private var metrics = MacMetricsPoller()

    var body: some Scene {
        WindowGroup {
            MacRootView()
                .environmentObject(store)
                .environmentObject(appState)
                .environmentObject(metrics)
                .frame(minWidth: 980, minHeight: 620)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Server Baru") {
                    appState.showNewServer = true
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Server") {
                Button("Refresh") {
                    appState.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
            CommandMenu("Bagian") {
                ForEach(Array(MacSection.allCases.enumerated()),
                        id: \.element.id) { index, section in
                    Button(section.title) {
                        appState.section = section
                    }
                    .keyboardShortcut(
                        KeyEquivalent(Character("\(index + 1)")),
                        modifiers: .command)
                }
            }
        }

        Settings {
            MacSettingsView()
                .environmentObject(store)
                .environmentObject(appState)
                .frame(width: 560, height: 620)
        }
    }
}
