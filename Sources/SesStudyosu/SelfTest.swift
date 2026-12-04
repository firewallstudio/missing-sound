import AppKit
import SesStudyosuKit

/// Self-test for agents: runs the app's real code against the real engine on a
/// /tmp data folder, prints PASS or FAIL per check, and quits with 0 or 1.
///   tools/selftest.sh
/// It reuses an installed runtime (APP_RUNTIME) and model folder (APP_MODELS).
/// Checks that need a downloaded model are skipped, with a SKIP line, when it is missing.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model m: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Paths.isOverridden, Paths.data.path.hasPrefix("/tmp") || Paths.data.path.hasPrefix("/private/tmp") else {
            print("SELFTEST refused: set APP_DATA to a folder in /tmp")
            finish(code: 1)
            return
        }
        Task {
            // S-002: bootstrap on an installed runtime is a quick "skip"
            let t0 = Date.now
            await m.launch()
            check("bootstrap finishes on an installed runtime", m.setup.finished && m.setup.error == nil,
                  m.setup.error.map { "\($0.step): \($0.message)" } ?? "")
            check("installed runtime skips setup (\(Int(Date.now.timeIntervalSince(t0))) s)", m.setup.skipped)

            // S-001: ready, lists, ping
            check("engine is ready after launch", m.phase == .ready, "\(m.phase)")
            guard m.phase == .ready else { return done() }
            check("options fill the language list", m.languages.count > 5, "\(m.languages.count)")
            check("model status lists three models", m.models.map(\.kind) == ["standart", "turbo", "cokdilli"])
            await until(20) { !m.deviceName.isEmpty }
            check("ping puts the device name in the status line", !m.deviceName.isEmpty && m.statusLine.contains(m.deviceName),
                  m.statusLine)
            print("INFO device: \(m.deviceName)")

            // S-004: a user error from the engine becomes the alert text
            m.text = "Hello."
            m.voiceSlug = "yok-boyle-bir-ses"
            m.modelKey = "standart"
            m.lang = "en"
            let standard = m.models.first { $0.kind == "standart" }?.downloaded == true
            if standard {
                m.generate()
                await until(30) { m.alert != nil }
                check("engine user error shows as the alert", m.alert == "Seçilen ses bulunamadı.", m.alert ?? "nil")
                check("an error leaves the page idle", m.generation == nil)
                m.alert = nil
            }
            m.voiceSlug = ""

            await voiceChecks(m)

            // S-003: a missing model opens the download sheet; models.done starts the generation
            if let missing = m.models.first(where: { !$0.downloaded }) {
                m.modelKey = missing.kind == "cokdilli" ? "otomatik" : missing.kind
                m.lang = missing.kind == "cokdilli" ? "de" : "en"
                m.generate()
                check("missing model opens the download window", m.download?.kind == missing.kind && m.generation == nil,
                      "\(String(describing: m.download))")
                check("download window shows name and size", (m.download?.name ?? "").count > 3 && (m.download?.total ?? 0) > 1_000_000_000)
                m.handle(event: "models.progress", body: ["kind": .string(missing.kind), "downloaded": 1_500_000_000, "total": 3_200_000_000])
                check("progress shows GB", Format.download(m.download?.downloaded ?? 0, of: m.download?.total ?? 0) == "1,5 / 3,2 GB")
                m.handle(event: "models.stopped", body: [:])
                check("stop keeps the window with Sürdür", m.download?.stopped == true && m.download?.running == false)
                m.closeDownload()
            } else {
                print("SKIP download window: every model is downloaded")
            }

            guard standard else {
                print("SKIP generation checks: İngilizce Standart model is not downloaded in \(Paths.models.path)")
                return await finishWithShutdown(m)
            }

            // S-004 + S-006: generate, newest entry selected, player loaded
            m.modelKey = "standart"
            m.lang = "en"
            m.project = "Öz test"
            m.text = "First line of the self test.\n\nSecond line here."
            let before = m.history.count
            m.generate()
            check("generate starts and locks the page", m.isGenerating && !m.canGenerate)
            await until(240) { !m.isGenerating }
            check("generation finishes", m.alert == nil && m.history.count == before + 1, m.alert ?? "count \(m.history.count)")
            check("new entry is first and selected", m.history.first?.file == m.selectedEntry && m.selectedEntry != nil)
            check("player loads the new entry", m.player.entry?.file == m.selectedEntry && m.player.duration > 1,
                  "duration \(m.player.duration)")
            check("progress used chunk counts", m.log.contains { $0.contains("Parça sayısı: 2") }, m.log.suffix(3).joined(separator: " | "))
            if m.player.entry != nil {
                m.player.toggle()
                try? await Task.sleep(for: .seconds(1.2))
                check("player plays and the clock moves", m.player.isPlaying && m.player.current > 0.5, "\(m.player.current)")
                m.player.toggle()
                check("player pauses", !m.player.isPlaying)
                m.player.seek(to: 1)
                check("seek moves the position", abs(m.player.current - 1) < 0.01)
            }

            // S-005: stop after the first part, then the same text resumes from the cache
            m.page = .generate
            m.text = "Stop test one.\n\nStop test two.\n\nStop test three.\n\nStop test four."
            m.generate()
            await until(120) { (m.generation?.done ?? 0) >= 1 || !m.isGenerating }
            m.stop()
            check("Durdur turns into Duruyor...", m.generation?.stopping == true)
            await until(120) { !m.isGenerating }
            check("stopped run returns to idle with a note", m.generation == nil && m.lastNote.hasPrefix("Durduruldu"), m.lastNote)
            m.generate()
            await until(240) { !m.isGenerating }
            let cached = m.log.filter { $0.contains("önbellekten") }.count
            check("restart takes made parts from the cache", cached >= 1, "\(cached) cached")

            await finishWithShutdown(m)
        }
    }

    /// S-007 to S-010: clone from wav, m4a and mp3, a too short clip, selection, preview, removal.
    /// Reference clips are made with `say`; no model is needed to add a voice.
    private static func voiceChecks(_ m: AppModel) async {
        let dir = Paths.data.deletingLastPathComponent().appending(path: "SesStudyosu-self-audio")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let speech = "This is a reference recording for the voice studio. It has to be long enough to clone, "
            + "so it keeps talking for a little while, with calm and clear words, in a quiet room."
        let aiff = dir.appending(path: "ref.aiff")
        let short = dir.appending(path: "kisa_kayit.aiff")
        let wav = dir.appending(path: "benim_sesim.wav")
        let m4a = dir.appending(path: "m4a-sesim.m4a")
        let mp3 = dir.appending(path: "mp3_sesim.mp3")
        await run("/usr/bin/say", ["-o", aiff.path, speech])
        await run("/usr/bin/say", ["-o", short.path, "Too short."])
        await run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", aiff.path, wav.path])
        await run("/usr/bin/afconvert", ["-f", "m4af", "-d", "aac", aiff.path, m4a.path])
        let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }
        if let ffmpeg { await run(ffmpeg, ["-y", "-loglevel", "error", "-i", aiff.path, mp3.path]) }

        let start = m.voices.count
        var files = [wav, m4a]
        if ffmpeg != nil { files.append(mp3) } else { print("SKIP mp3 clone: ffmpeg not found") }
        for file in files {
            m.openVoiceForm(file: file)
            check("dropped \(file.pathExtension) fills the name", m.voiceForm?.name == VoiceRules.suggestedName(for: file),
                  m.voiceForm?.name ?? "nil")
            await m.saveVoice()
            check("\(file.pathExtension) becomes a voice and is selected",
                  m.voiceForm == nil && m.voices.contains { $0.slug == m.voiceSlug && $0.name == VoiceRules.suggestedName(for: file) },
                  m.voiceForm?.error ?? "slug \(m.voiceSlug)")
        }
        var names = files.map { VoiceRules.suggestedName(for: $0) }
        check("every clone is listed", m.voices.count == start + files.count, "\(m.voices.count)")
        check("selected voice is remembered", UserDefaults.standard.string(forKey: AppModel.voiceKey) == m.voiceSlug)

        m.openVoiceForm(file: short)
        await m.saveVoice()
        check("too short clip shows the engine message and the window stays",
              m.voiceForm?.error?.hasPrefix("Kayıt çok kısa") == true && m.voices.count == start + files.count,
              m.voiceForm?.error ?? "nil")
        m.closeVoiceForm()
        check("Vazgeç closes the window", m.voiceForm == nil)

        // S-009 without a microphone: a recording under 6 s cannot be saved
        check("recording rules: 5 s no, 6 s yes", !VoiceRules.canSaveRecording(seconds: 5) && VoiceRules.canSaveRecording(seconds: 6))
        m.openVoiceForm(source: .microphone)
        m.useRecording()
        check("no recording leaves Kaydet off", m.voiceForm?.canSave == false)
        let tooShort = FileManager.default.temporaryDirectory.appending(path: "ses-kayit-selftest-kisa.wav")
        try? FileManager.default.copyItem(at: wav, to: tooShort)
        m.recorder.simulateFinished(file: tooShort, seconds: 4)
        check("a 4 s recording leaves Kaydet off", m.voiceForm?.path.isEmpty == true && m.voiceForm?.canSave == false)
        let recorded = FileManager.default.temporaryDirectory.appending(path: "ses-kayit-selftest.wav")
        try? FileManager.default.copyItem(at: wav, to: recorded)
        m.voiceForm?.name = "Mikrofon sesim"
        m.recorder.simulateFinished(file: recorded, seconds: 12)
        check("a finished recording fills the form", m.voiceForm?.path == recorded.path && m.voiceForm?.canSave == true)
        await m.saveVoice()
        check("the recording becomes a voice", m.voiceForm == nil && m.voices.contains { $0.name == "Mikrofon sesim" },
              m.voiceForm?.error ?? "")
        check("the temporary recording is cleaned up", !FileManager.default.fileExists(atPath: recorded.path))
        names.append("Mikrofon sesim")
        m.closeVoiceForm()

        // S-010: preview, then removal (the view asks first; this is the confirmed action)
        guard let v = m.voices.first(where: { $0.slug == m.voiceSlug }) else { return }
        m.previewVoice(v)
        check("Dinle plays the reference", m.playingVoice == v.slug && m.isPreviewPlaying)
        m.previewVoice(v)
        check("second press stops it", m.playingVoice == nil)
        for voice in m.voices where names.contains(voice.name) {
            m.voiceToRemove = voice
            await m.removeVoice(voice)
        }
        check("removed voices leave the list", m.voices.count == start && m.voiceToRemove == nil, "\(m.voices.count)")
        check("removing the selected voice falls back to Hazır ses", m.voiceSlug.isEmpty, m.voiceSlug)
        try? FileManager.default.removeItem(at: dir)
    }

    private static func run(_ tool: String, _ args: [String]) async {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { print("INFO \(tool) failed: \(error)"); return }
        while p.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// S-001: shutdown closes the process; then crash once (restarts), crash twice (error).
    private static func finishWithShutdown(_ m: AppModel) async {
        if let pid = m.engine?.pid {
            m.engine?.shutdown()
            check("shutdown ends the engine process", kill(pid, 0) != 0)
        }
        await m.startEngine()
        check("engine starts again", m.phase == .ready)
        if let pid = m.engine?.pid {
            kill(pid, SIGKILL)
            await until(30) { m.engine?.ready == true && m.engine?.pid != pid }
            check("engine restarts once after a crash", m.phase == .ready && m.engine?.pid != pid, "\(m.phase)")
            if let pid2 = m.engine?.pid {
                kill(pid2, SIGKILL)
                await until(15) { if case .failed = m.phase { return true }; return false }
                if case .failed(let msg) = m.phase {
                    check("second crash shows an error", msg.contains("iki kez"), msg)
                } else {
                    check("second crash shows an error", false, "\(m.phase)")
                }
            }
        }
        done()
    }

    private static func done() {
        print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
        finish(code: failures == 0 ? 0 : 1)
    }

    private static func until(_ seconds: Double, _ cond: () -> Bool) async {
        let end = Date.now.addingTimeInterval(seconds)
        while !cond() && Date.now < end { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
