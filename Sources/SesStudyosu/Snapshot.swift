import AppKit
import IOKit.pwr_mgt
import SwiftUI
import SesStudyosuKit

/// Screenshot mode for agents. Runs no engine: each scene puts sample state
/// into the model (the screens named in docs/STORIES.md), then captures the window.
///   APP_DATA=/tmp/x APP_SNAPSHOT=/tmp/shots ~/Applications/SesStudyosu.app/Contents/MacOS/SesStudyosu
/// writes <scene>.png (dark only: the app's look is Missing's dark glass) and
/// <scene>-layout.json. APP_SNAPSHOT_PAGES=generate-idle,player limits the scenes;
/// add "settings" for the Settings window. APP_LANG=tr gives the Turkish screens; what the
/// engine would write (language names, model names, notes, errors) follows the language too.
enum Snapshot {
    static var requested: Bool { !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty }

    enum Scene: String, CaseIterable {
        case mainEmpty = "main-empty"
        case setupRunning = "setup-running"
        case setupError = "setup-error"
        case generateIdle = "generate-idle"
        case generateRunning = "generate-running"
        case modelDownload = "model-download"
        case modelDownloading = "model-downloading"
        case player
        case historyList = "history-list"
        case historyEmpty = "history-empty"
        case partsList = "parts-list"
        case partsRunning = "parts-running"
        case partsEmpty = "parts-empty"
        case voicesEmpty = "voices-empty"
        case voicesList = "voices-list"
        case voiceAddSheet = "voice-add-sheet"
        case voiceRecordSheet = "voice-record-sheet"
        case voiceStyleSheet = "voice-style-sheet"
        case partsSplit = "parts-split"
        case updatePopup = "update-popup"
        case updateDownloading = "update-downloading"
    }

    static let sampleRelease = ReleaseInfo(
        version: "0.2.0",
        body: "- Preview with another voice while generating\n- Search in History\n- Less memory on long texts\n\n"
            + "## Türkçe\n\n- Seslendirme sürerken başka sesle önizleme\n- Geçmişte arama\n- Uzun metinlerde daha az bellek",
        zipURL: URL(string: "https://github.com/firewallstudio/ses-studyosu/releases/download/v0.2.0/SesStudyosu.zip")!,
        page: URL(string: "https://github.com/firewallstudio/ses-studyosu/releases/tag/v0.2.0")!)

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        guard Paths.isOverridden else {
            print("SNAPSHOT refused: set APP_DATA to a folder in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            for scene in Scene.allCases where only?.contains(scene.rawValue) ?? true {
                apply(scene, to: model)
                try? await Task.sleep(for: .seconds(0.9))
                capture(to: "\(dir)/\(scene.rawValue).png")
            }
            if only == nil || only?.contains("settings") == true {
                apply(.generateIdle, to: model)
                model.importNote = Format.imported(voices: 2, texts: 1, outputs: 5)
                model.settings.exaggeration = 0.65
                model.settings.seed = 42
                model.download = Download(kind: "turbo", name: turboName, downloaded: 1_234_000_000, total: 4_000_000_000,
                                          running: true, thenGenerate: false, started: true, speed: 2_400_000, remaining: 1150)
                model.updater.preview(.available, latest: sampleRelease)
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                for tab in SettingsTab.allCases {
                    model.settingsTab = tab
                    openSettings()
                    try? await Task.sleep(for: .seconds(1))
                    let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                    capture(to: "\(dir)/settings-\(tab.rawValue).png", window: settings)
                }
            }
            print("SNAPSHOT done \(dir)")
            NSApp.terminate(nil)
        }
    }

    // MARK: Sample state

    static let sampleText = """
    # Bölüm 1
    The lighthouse keeper had not spoken to anyone in eleven days. Every morning he climbed the iron stairs, wiped the salt from the great lens, and wrote a single line in the logbook.

    [beat]

    On the twelfth day, a boat appeared on the horizon. It was too small for the open sea, and it was coming straight for the rocks.
    """

    static var turboName: String { L("English Turbo", "İngilizce Turbo") }

    static let sampleEntries = [
        Entry(file: "deniz-feneri.wav", path: "/tmp/deniz-feneri.wav", textPath: "/tmp/deniz-feneri.txt", project: "Deniz Feneri - Bölüm 1", voice: "Benim sesim",
              lang: "en", model: "standart", seconds: 1445, words: 3612, created: "2026-12-04 17:42"),
        Entry(file: "kayip-sehir.wav", path: "/tmp/kayip-sehir.wav", textPath: "/tmp/kayip-sehir.txt", project: "Kayıp Şehir Belgeseli", voice: "",
              lang: "en", model: "turbo", seconds: 612, words: 1530, created: "2026-12-03 21:10"),
        Entry(file: "seslendirme.wav", path: "/tmp/seslendirme.wav", textPath: "/tmp/seslendirme.txt", project: "Seslendirme", voice: "",
              lang: "en", model: "standart", seconds: 74, words: 180, created: "2026-12-03 18:02", title: "Nobody answered the"),
        Entry(file: "tarih-notlari.wav", path: "/tmp/tarih-notlari.wav", project: "Tarih Notları 12", voice: "Benim sesim",
              lang: "tr", model: "cokdilli", seconds: 845, words: 2011, created: "2026-12-01 09:05"),
    ]

    static let sampleWorks = [
        Work(id: "20261204-174200-a1b2", title: "The lighthouse keeper", created: "2026-12-04 17:42", voice: "Benim sesim",
             total: 6, ready: 4, failed: 1, seconds: 52, voiceSlug: "benim-sesim", model: "standart"),
        Work(id: "20261203-211000-c3d4", title: "Kayıp Şehir Belgeseli", created: "2026-12-03 21:10", voice: "",
             total: 41, ready: 41, seconds: 612, merged: "kayip-sehir.wav"),
    ]

    static let sampleParts = [
        Part(index: 0, text: "The lighthouse keeper had not spoken to anyone in eleven days.", pause: "cumle", seconds: 5, path: "/tmp/p1.wav"),
        Part(index: 1, text: "Every morning he climbed the iron stairs, wiped the salt from the great lens, and wrote a single line in the logbook.",
             pause: "uzun", seconds: 9, path: "/tmp/p2.wav"),
        Part(index: 2, text: "On the twelfth day, a boat appeared on the horizon.", pause: "cumle", seconds: 4, path: "/tmp/p3.wav", style: "heyecanli"),
        Part(index: 3, text: "It was too small for the open sea, and it was coming straight for the rocks.", pause: "paragraf",
             status: .failed, error: "memory"),
        Part(index: 4, text: "He lit the lamp early that evening.", pause: "cumle", seconds: 3, path: "/tmp/p5.wav", style: "uzgun"),
        Part(index: 5, text: "Nobody answered.", pause: "son", status: .waiting),
    ]

    static var sampleStyles: [VoiceStyle] {
        [VoiceStyle(key: "mutlu", name: L("Happy", "Mutlu"), seconds: 17, path: "/tmp/s1.wav"),
         VoiceStyle(key: "uzgun", name: L("Sad", "Üzgün"), seconds: 21, path: "/tmp/s2.wav"),
         VoiceStyle(key: "heyecanli", name: L("Excited", "Heyecanlı"), seconds: 15, path: "/tmp/s3.wav")]
    }

    static func apply(_ scene: Scene, to m: AppModel) {
        m.works = sampleWorks
        m.workID = sampleWorks[0].id
        m.parts = sampleParts.map { p in
            var p = p
            if p.status == .failed {
                p.error = L("Not enough memory. Close other apps and regenerate this part.", "Bellek yetmedi. Başka uygulamaları kapatıp bu parçayı yeniden üret.")
            }
            return p
        }
        m.styleSuggestions = AppModel.standardStyles
        m.drafts = [:]
        m.workToRemove = nil
        m.merging = false
        m.collapsedDays = []
        m.alert = nil
        m.download = nil
        m.voiceForm = nil
        m.voiceToRemove = nil
        m.entryToRemove = nil
        m.updater.showPopup = false
        m.updater.preview(.idle, latest: nil)
        m.textNote = ""
        m.textStats = ""
        m.texts = ["Deniz Feneri - Bölüm 1", "Kayıp Şehir Belgeseli"]
        m.generation = nil
        m.lastNote = ""
        m.player.stop()
        m.player.clear()
        m.deviceName = "Apple Silicon (GPU)"
        m.engineVersion = "1.0.0"
        m.status = .ready
        m.phase = .ready
        m.page = .generate
        m.languages = [Choice(id: "en", name: L("English", "İngilizce")), Choice(id: "tr", name: L("Turkish", "Türkçe")),
                       Choice(id: "de", name: L("German", "Almanca"))]
        m.modelChoices = [Choice(id: "otomatik", name: L("Automatic", "Otomatik")),
                          Choice(id: "standart", name: L("English - Standard", "İngilizce - Standart")),
                          Choice(id: "turbo", name: L("English - Turbo (fast)", "İngilizce - Turbo (hızlı)")),
                          Choice(id: "cokdilli", name: L("Multilingual (23 languages)", "Çok dilli (23 dil)"))]
        m.voices = [Voice(slug: "benim-sesim", name: "Benim sesim", lang: "en", seconds: 24, created: "2026-12-02", styles: sampleStyles)]
        m.styleToRemove = nil
        m.models = [ModelStatus(kind: "standart", name: L("English Standard", "İngilizce Standart"), downloaded: true, bytesOnDisk: 3_200_000_000, approxBytes: 3_200_000_000),
                    ModelStatus(kind: "turbo", name: turboName, downloaded: false, bytesOnDisk: 0, approxBytes: 4_000_000_000),
                    ModelStatus(kind: "cokdilli", name: L("Multilingual", "Çok dilli"), downloaded: false, bytesOnDisk: 0, approxBytes: 3_200_000_000)]
        m.history = sampleEntries
        m.project = "Deniz Feneri - Bölüm 1"
        m.voiceSlug = "benim-sesim"
        m.lang = "en"
        m.modelKey = "otomatik"
        m.text = sampleText
        m.selectedEntry = nil

        switch scene {
        case .mainEmpty:
            m.voices = []
            m.history = []
            m.project = ProjectName.standard()
            m.voiceSlug = ""
            m.text = ""
        case .setupRunning:
            m.phase = .setup
            var p = SetupProgress()
            p.apply(line: #"{"step":"uv","status":"done","message":"uv 0.9.2"}"#)
            p.apply(line: #"{"step":"python","status":"done","message":"\#(L("Python 3.11 ready", "Python 3.11 hazır"))"}"#)
            p.apply(line: #"{"step":"venv","status":"done","message":"\#(L("Environment ready", "Sanal ortam hazır"))"}"#)
            p.apply(line: #"{"step":"deps","status":"start","message":"\#(L("Downloading packages (about 300 MB, a few minutes depending on your connection)", "Paketler indiriliyor (yaklaşık 300 MB, bağlantı hızına göre birkaç dakika)"))"}"#)
            for l in ["Resolved 110 packages in 4.57s", "Downloading torch (63.4MiB)", "Downloading llvmlite (38.7MiB)",
                      "Downloading resemble-perth (32.8MiB)", "Downloading gradio (23.0MiB)", "Downloading scipy (19.4MiB)",
                      "Downloading numpy (13.3MiB)", " Downloaded numpy", " Downloaded scipy", " Downloaded gradio"] {
                p.apply(line: #"{"step":"deps","status":"log","message":"\#(l)"}"#)
            }
            m.setup = p
            m.setupSpeed = 3_100_000
        case .setupError:
            m.phase = .setup
            var p = SetupProgress()
            p.apply(line: #"{"step":"uv","status":"start","message":"\#(L("Downloading the installer", "Kurulum aracı indiriliyor"))"}"#)
            p.apply(line: #"{"step":"uv","status":"error","message":"\#(L("Could not download uv. Check your internet connection.", "uv indirilemedi. İnternet bağlantını kontrol et."))"}"#)
            m.setup = p
        case .generateIdle:
            m.textStats = Format.stats(words: 63, chunks: 4, minutes: 0.4)
            m.lastNote = L("Stopped: \(Format.parts(done: 31, total: 144)) ready. You can generate the rest on Parts.",
                           "Durduruldu: 31 / 144 parça hazır. Parçalar'da kalanları üretebilirsin.")
        case .generateRunning:
            m.generation = Generation(job: "a1b2c3d4", done: 12, total: 144, remaining: 1260,
                                      line: L("Generating part 13/144", "Parça 13/144 üretiliyor") + ": \"Every morning he climbed the iron stairs…\"")
        case .modelDownload:
            m.modelKey = "turbo"
            m.download = Download(kind: "turbo", name: turboName, total: 4_000_000_000)
        case .modelDownloading:
            m.modelKey = "turbo"
            m.download = Download(kind: "turbo", name: turboName, downloaded: 1_234_000_000, total: 4_000_000_000,
                                  running: true, started: true, speed: 2_400_000, remaining: 1150)
        case .player:
            m.page = .history
            m.selectedEntry = sampleEntries[0].file
            m.player.preview(sampleEntries[0], at: 83)
        case .historyList:
            m.page = .history
            m.selectedEntry = sampleEntries[0].file
            m.collapsedDays = ["2026-12-01"]
        case .updatePopup:
            m.updater.preview(.available, latest: sampleRelease)
            m.updater.showPopup = true
        case .updateDownloading:
            m.updater.preview(.downloading, latest: sampleRelease, downloaded: 96_000_000, total: 228_000_000, speed: 5_200_000)
        case .partsList:
            m.page = .parts
            m.drafts = [2: "On the twelfth day, a small boat appeared on the horizon."]
            m.lastNote = L("1 part could not be generated. Regenerate the red ones on Parts.", "1 parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret.")
        case .partsRunning:
            m.page = .parts
            m.generation = Generation(job: "a1b2c3d4", done: 0, total: 2, remaining: 40,
                                      line: L("[1/2] generating", "[1/2] üretiliyor") + " · It was too small for the open sea…", work: sampleWorks[0].id, parts: [3, 5])
        case .partsEmpty:
            m.page = .parts
            m.works = []
            m.workID = nil
            m.parts = []
        case .historyEmpty:
            m.page = .history
            m.history = []
        case .voicesEmpty:
            m.page = .voices
            m.voices = []
            m.voiceSlug = ""
        case .voicesList:
            m.page = .voices
            m.voices = [Voice(slug: "benim-sesim", name: "Benim sesim", lang: "en", note: L("Studio microphone", "Stüdyo mikrofonu"), seconds: 24, created: "2026-12-02 14:10",
                              styles: sampleStyles),
                        Voice(slug: "anlatici-tr", name: "Anlatıcı (Türkçe)", lang: "tr", seconds: 18, created: "2026-11-28 09:30"),
                        Voice(slug: "fisilti", name: "Fısıltı", lang: "en", note: L("Suspense chapters", "Gerilim bölümleri"), seconds: 31, created: "2026-11-20 22:05")]
        case .voiceAddSheet:
            m.page = .voices
            m.voiceForm = VoiceForm(source: .file, name: "Benim sesim", path: "/Users/ben/Desktop/referans_kayit.m4a", lang: "en",
                                    error: L("The recording is too short (4.2 s). At least 6 s, ideally 15-20 s.", "Kayıt çok kısa (4.2 sn). En az 6 sn, ideali 15-20 sn."))
        case .voiceRecordSheet:
            m.page = .voices
            m.voiceForm = VoiceForm(source: .microphone, name: "Mikrofon sesim", lang: "tr")
        case .voiceStyleSheet:
            m.page = .voices
            m.voiceForm = VoiceForm(source: .file, name: L("Happy", "Mutlu"), path: "/Users/ben/Desktop/mutlu_okuma.wav", lang: "en", styleOf: m.voices[0])
        case .partsSplit:
            // "Parçalara böl": nothing generated yet, emotions chosen per part
            m.page = .parts
            m.works[0].ready = 0
            m.works[0].failed = 0
            m.works[0].seconds = 0
            m.parts = sampleParts.map { Part(index: $0.index, text: $0.text, pause: $0.pause, status: .waiting, style: $0.style) }
            m.lastNote = L("Split into parts, nothing generated yet. Choose each part's emotion, then press Generate.",
                           "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas.")
        }
    }

    // MARK: Capture

    /// Captures the real window with screencapture, so glass looks as on screen.
    /// Needs Screen Recording permission for the app that started this one.
    private static func capture(to path: String, window: NSWindow? = nil) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, glass is blank)")
        }
    }
}
