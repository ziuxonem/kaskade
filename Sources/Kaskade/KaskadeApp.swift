import SwiftUI

@main
struct KaskadeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: TorrentStore

    init() {
        Migration.fromQB()
        _store = State(initialValue: TorrentStore())
    }

    var body: some Scene {
        Window("Kaskade", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 640, minHeight: 300)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 560)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { store.showSettings = true }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .sidebar) {
                Button(store.showContents ? "Hide Contents" : "Show Contents") { store.showContents.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
            CommandMenu("Torrents") {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
                Button("Find") { store.searchFocusRequest += 1 }
                    .keyboardShortcut("f")
                Divider()
                Button("Show Comment") { store.toggleComment(store.current) }
                    .keyboardShortcut("i")
                Button(store.selectionStopped ? "Start" : "Stop") {
                    store.toggleRunning(store.selectedHashes)
                }
                .keyboardShortcut("p")
                Button(store.selectionForced ? "Turn Off Force Start" : "Force Start") {
                    store.toggleForceStart(store.selectedHashes)
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                Button("Restart") { store.restart(store.selectedHashes) }
                Button("Force Recheck") { store.recheck(store.selectedHashes) }
                Button("Force Reannounce") { store.reannounce(store.selectedHashes) }
                Button("Start All") { store.setRunning(true, hashes: ["all"]) }
                Button("Stop All") { store.setRunning(false, hashes: ["all"]) }
                Divider()
                Button("Show in \(store.fileViewerName) (Return)") { store.showInFinder(store.selectedHashes) }
                Button("Set Download Location…") { store.chooseLocation(store.selectedHashes) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Open Comment Link (⇧Return)") { store.openLink(store.current) }
                    .keyboardShortcut("o")
                Button("Copy Magnet Link") { store.copyMagnet(store.selectedHashes) }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Copy Comment") { store.copyComment(store.current) }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                // No ⌘⌫ shortcut here: it would fire while editing the search field.
                // Bare ⌫/⌦ in the list is handled by the key monitor in ContentView.
                Button("Remove Torrent (⌫)") { store.remove(store.selectedHashes) }
                Button("Remove Torrent and Delete Files (⇧⌫)") { store.remove(store.selectedHashes, deleteFiles: true) }
                Divider()
                ForEach(TorrentFilter.allCases.filter { $0.rawValue < 9 }) { f in
                    Button(f.title) { store.filter = f }
                        .keyboardShortcut(KeyEquivalent(Character("\(f.rawValue + 1)")))
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Kaskade used to be called QB. On first launch, take over its settings
/// (server, columns, pane widths); the Keychain password is shared already.
enum Migration {
    static func fromQB() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromQB") else { return }
        defaults.set(true, forKey: "migratedFromQB")
        guard let old = UserDefaults(suiteName: "local.qb.app")?.persistentDomain(forName: "local.qb.app") else { return }
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }
}
