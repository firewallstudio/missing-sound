import AppKit
import SwiftUI
import SesStudyosuKit

// Missing Sound (the target and the executable keep the first name, SesStudyosu)
//   SesStudyosu                          the app
//   APP_DATA=<dir in /tmp> SesStudyosu   use another data folder (tests, snapshots)
//   APP_RUNTIME=<dir> APP_MODELS=<dir>   use an installed runtime / model folder (tests)
//   APP_SNAPSHOT=<dir> SesStudyosu       save a PNG of every screen in Snapshot.Scene, then quit (no engine)
//   SesStudyosu --selftest               start the real engine on a /tmp data folder, run checks, quit 0 or 1
//   APP_GRID=1 SesStudyosu               draw the grid and the layout probes over the window

@main
struct SesStudyosuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Missing Sound", id: "main") {
            ContentView()
                .environment(model)
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .onAppear { SpaceKey.install(model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("Check for Updates…", "Güncellemeleri Denetle…")) { model.checkForUpdates() }
                    .disabled(model.updater.isBusy)
            }
            CommandGroup(replacing: .newItem) {
                Button(L("Clone a Voice…", "Ses Klonla…")) { model.page = .voices; model.openVoiceForm() }
                    .keyboardShortcut("n")
                    .disabled(model.phase != .ready || model.voiceForm != nil)
                Button(L("Open Text…", "Metin Aç…")) { model.chooseTextFile() }
                    .keyboardShortcut("o")
                    .disabled(model.isBusy)
            }
            CommandGroup(replacing: .saveItem) {
                Button(L("Save Text", "Metni Kaydet")) { Task { await model.saveText() } }
                    .keyboardShortcut("s")
                    .disabled(!model.canSaveText)
            }
            CommandMenu(L("Voiceover", "Seslendirme")) {
                Button(L("Generate", "Seslendir")) { model.generate() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canGenerate)
                Button(L("Split into Parts", "Parçalara Böl")) { model.split() }
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                    .disabled(!model.canGenerate)
                Button(L("Stop", "Durdur")) { model.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isGenerating)
                Divider()
                Button(L("Merge Parts", "Parçaları Birleştir")) { model.page = .parts; model.merge() }
                    .keyboardShortcut("b")
                    .disabled(!model.canMerge)
                Button(L("Generate Missing Parts", "Eksik Parçaları Üret")) { model.page = .parts; model.generateMissing() }
                    .keyboardShortcut("r")
                    .disabled(!model.canGenerateMissing && !model.parts.contains(where: model.isEdited))
                Divider()
                Button(model.player.isPlaying ? L("Pause", "Duraklat") : L("Play", "Oynat")) { model.player.toggle() }
                    .disabled(model.player.entry == nil)
            }
            CommandGroup(after: .sidebar) {
                ForEach(Array(SidebarPage.allCases.enumerated()), id: \.element) { i, page in
                    Button(page.title) { model.page = page }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

extension AppModel {
    static let shared = AppModel()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        SystemLanguage.follow(Language.current)
        if !SelfTest.requested, !Snapshot.requested { Updater.adoptNewName() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting during a generation asks first (S-005). The cache keeps the
    /// finished parts, so a restart picks up where it stopped.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = AppModel.shared
        guard model.isBusy, !SelfTest.requested, !Snapshot.requested else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = model.isGenerating ? L("Generation in progress", "Seslendirme sürüyor") : L("Downloading the model", "Model indiriliyor")
        alert.informativeText = model.isGenerating
            ? L("If you quit, generation stops. Start again with the same text and the finished parts come from the cache.", "Çıkarsan üretim durur. Aynı metinle tekrar başlatınca hazır parçalar önbellekten gelir.")
            : L("If you quit, the download stops. Finished files stay; start again and the rest downloads.", "Çıkarsan indirme durur. Tamamlanan dosyalar kalır, tekrar başlatınca gerisi iner.")
        alert.addButton(withTitle: L("Quit", "Çık"))
        alert.addButton(withTitle: L("Cancel", "Vazgeç"))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.quit()
        // The self-test's result becomes the exit code, after a normal quit.
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}
