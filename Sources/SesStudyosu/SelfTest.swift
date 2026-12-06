import AppKit
import SesStudyosuKit

/// Self-test for agents: runs the app's real code against the real engine on a
/// /tmp data folder, prints PASS or FAIL per check, and quits with 0 or 1.
///   tools/selftest.sh
/// It reuses an installed runtime (APP_RUNTIME) and model folder (APP_MODELS).
/// Checks that need a downloaded model are skipped, with a SKIP line, when it is missing.
/// The checks hold in both languages (tools/selftest.sh runs English; APP_LANG=tr runs Turkish):
/// texts the app makes are compared through `L`, texts the engine makes only by their kind.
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
            print("INFO language: \(Language.current.rawValue)")
            await languageChecks(m)

            // S-004: a user error from the engine becomes the alert text
            m.text = "Hello."
            m.voiceSlug = "yok-boyle-bir-ses"
            m.modelKey = "standart"
            m.lang = "en"
            let standard = m.models.first { $0.kind == "standart" }?.downloaded == true
            if standard {
                m.generate()
                await until(30) { m.alert != nil }
                // kind "user": the engine's own sentence, with no "Unexpected error" in front
                check("engine user error shows as the alert", m.alert?.isEmpty == false && m.alert?.contains(unexpected) == false,
                      m.alert ?? "nil")
                check("an error leaves the page idle", m.generation == nil)
                m.alert = nil
            }
            m.voiceSlug = ""

            await voiceChecks(m)
            await textChecks(m)
            await settingsChecks(m)
            await updaterChecks()

            // S-003: a missing model opens the download sheet; models.done starts the generation
            if let missing = m.models.first(where: { !$0.downloaded }) {
                m.modelKey = missing.kind == "cokdilli" ? "otomatik" : missing.kind
                m.lang = missing.kind == "cokdilli" ? "de" : "en"
                m.generate()
                check("missing model opens the download window", m.download?.kind == missing.kind && m.generation == nil,
                      "\(String(describing: m.download))")
                check("download window shows name and size", (m.download?.name ?? "").count > 3 && (m.download?.total ?? 0) > 1_000_000_000)
                m.handle(event: "models.progress", body: ["kind": .string(missing.kind), "downloaded": 1_500_000_000, "total": 3_200_000_000])
                check("progress shows GB", Format.download(m.download?.downloaded ?? 0, of: m.download?.total ?? 0) == L("1.5 / 3.2 GB", "1,5 / 3,2 GB"))
                try? await Task.sleep(for: .seconds(1))
                m.handle(event: "models.progress", body: ["kind": .string(missing.kind), "downloaded": 1_503_000_000, "total": 3_200_000_000])
                let speed = m.download?.speed ?? 0
                check("download speed is measured in MB/s", speed > 1_500_000 && speed < 3_500_000 && m.download?.remaining != nil,
                      "\(speed)")
                m.handle(event: "models.stopped", body: [:])
                check("stop keeps the window with Resume", m.download?.stopped == true && m.download?.running == false)
                m.closeDownload()
            } else {
                print("SKIP download window: every model is downloaded")
            }

            guard standard else {
                print("SKIP generation checks: the English Standard model is not downloaded in \(Paths.models.path)")
                return await finishWithShutdown(m)
            }

            // S-004 + S-024: generate; the parts wait on Parts, nothing is merged yet
            m.modelKey = "standart"
            m.lang = "en"
            m.project = "Öz test"
            m.text = "First line of the self test.\n\nSecond line here."
            let before = m.history.count
            m.generate()
            check("generate starts and locks the page", m.isGenerating && !m.canGenerate)
            await until(240) { !m.isGenerating }
            await until(10) { m.parts.count == 2 && m.work?.ready == 2 }
            check("generation ends on Parts with every part ready", m.alert == nil && m.page == .parts
                  && m.parts.map(\.status) == [.ready, .ready] && m.work?.title == "Öz test",
                  m.alert ?? "\(m.page) \(m.parts.map(\.status.rawValue)) \(m.work?.title ?? "-")")
            check("nothing reaches History before the merge", m.history.count == before && m.canMerge)
            check("the engine's log lines arrive and the work has two parts", !m.log.isEmpty && m.work?.total == 2,
                  m.log.suffix(3).joined(separator: " | "))
            if let p = m.parts.first {
                m.play(p)
                check("a part plays on its own", m.isPlaying(p) && m.player.duration > 0.5, "\(m.player.duration)")
                m.play(p)
            }

            // S-024: fix the text of one part, regenerate only that part, then merge
            if m.parts.count == 2 {
                let old = m.parts[1]
                m.drafts[1] = "Second line, fixed."
                check("an edited part is marked and blocks nothing yet", m.isEdited(old) && m.canMerge)
                m.regenerate(old)
                await until(10) { m.isGenerating }
                check("the edit is saved and only that part is generated", m.parts[1].text == "Second line, fixed."
                      && m.generation?.parts == [1], "\(m.parts[1].text) \(m.generation?.parts ?? [])")
                await until(240) { !m.isGenerating }
                await until(10) { m.work?.ready == 2 }
                check("the regenerated part is ready with new audio", m.parts[1].status == .ready && m.parts[1].path != old.path
                      && !FileManager.default.fileExists(atPath: old.path), m.parts[1].path)
            }
            m.merge()
            await until(30) { m.history.count == before + 1 }
            check("Merge adds one entry to History", m.alert == nil && m.history.count == before + 1, m.alert ?? "count \(m.history.count)")
            check("new entry is first and selected", m.history.first?.file == m.selectedEntry && m.selectedEntry != nil && m.page == .history)
            check("player loads the new entry", m.player.entry?.file == m.selectedEntry && m.player.duration > 1,
                  "duration \(m.player.duration)")
            check("the work remembers its merge", m.work?.merged == m.history.first?.file, m.work?.merged ?? "-")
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
            m.project = ProjectName.standard()
            m.text = "Stop test one.\n\nStop test two.\n\nStop test three.\n\nStop test four."
            m.generate()
            await until(120) { (m.generation?.done ?? 0) >= 1 || !m.isGenerating }
            m.stop()
            check("Stop turns into Stopping...", m.generation?.stopping == true)
            await until(120) { !m.isGenerating }
            check("stopped run returns to idle with a note", m.generation == nil && m.lastNote.hasPrefix(L("Stopped", "Durduruldu")), m.lastNote)
            await until(10) { !m.parts.isEmpty }
            check("the stopped work keeps its finished parts", m.work.map { $0.ready >= 1 && $0.ready < $0.total } == true && !m.canMerge,
                  "\(m.work?.ready ?? -1)/\(m.work?.total ?? -1)")
            m.generateMissing()
            await until(10) { m.isGenerating }
            await until(240) { !m.isGenerating }
            await until(10) { m.canMerge }
            check("Generate missing finishes the stopped work", m.work.map { $0.ready == $0.total && $0.total == 4 } == true,
                  "\(m.work?.ready ?? -1)/\(m.work?.total ?? -1)")
            let count = m.history.count
            m.merge()
            await until(30) { m.history.count == count + 1 }
            check("without a project name the title is the text's first words", m.history.first?.title == "Stop test one",
                  m.history.first?.title ?? "-")
            check("History groups the entries under today",
                  Days.group(m.history, created: \.created).first.map { Days.title($0.key) } == L("Today", "Bugün"))
            let (madeText, madeProject) = (m.text, m.project)
            await emotionChecks(m)
            (m.text, m.project) = (madeText, madeProject)      // historyChecks compares with the last merged text
            await historyChecks(m)

            await finishWithShutdown(m)
        }
    }

    /// S-028: an emotion recording under a voice, split without generating, an emotion per part, then generate.
    private static func emotionChecks(_ m: AppModel) async {
        let dir = Paths.data.deletingLastPathComponent().appending(path: "SesStudyosu-self-emotion")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let main = dir.appending(path: "duygu_testi.wav"), happy = dir.appending(path: "mutlu.wav")
        for (file, voice, words) in [(main, "Daniel", "This is the calm main recording of the narrator, long enough to clone, spoken in a quiet room without any hurry."),
                                     (happy, "Samantha", "What a wonderful day this is, I am so happy to be reading this out loud for you, it really is great fun! "
                                         + "Every single word makes me smile, and I could keep going like this all afternoon.")] {
            let aiff = file.deletingPathExtension().appendingPathExtension("aiff")
            await run("/usr/bin/say", ["-v", voice, "-o", aiff.path, words])
            await run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", aiff.path, file.path])
        }
        m.openVoiceForm(file: main)
        await m.saveVoice()
        guard let voice = m.voices.first(where: { $0.slug == m.voiceSlug && $0.name == "Duygu testi" }) else {
            return check("emotion test voice is added", false, m.voiceForm?.error ?? m.voiceSlug)
        }
        check("a new voice has no emotions", voice.styles.isEmpty)
        m.openStyleForm(for: voice)
        check("Add emotion opens the window for that voice", m.voiceForm?.styleOf?.slug == voice.slug && m.voiceForm?.canSave == false)
        m.voiceForm?.name = "Mutlu"
        VoiceFormOverlay.setFile(happy, on: m)
        check("the file does not rename the emotion", m.voiceForm?.name == "Mutlu")
        await m.saveVoice()
        let styled = m.voices.first { $0.slug == voice.slug }
        check("the emotion is saved under the voice", m.voiceForm == nil && styled?.styles.map(\.key) == ["mutlu"],
              m.voiceForm?.error ?? "\(styled?.styles.map(\.key) ?? [])")
        guard let styled, let style = styled.styles.first else {
            m.closeVoiceForm()
            if let v = m.voices.first(where: { $0.slug == voice.slug }) { await m.removeVoice(v) }
            return
        }
        m.previewStyle(styled, style)
        check("the emotion recording plays", m.playingVoice == m.styleKey(styled, style) && m.isPreviewPlaying)
        m.previewStyle(styled, style)

        // Split first: parts appear without audio, nothing is generated
        let entries = m.history.count
        m.page = .generate
        m.project = "Duygu denemesi"
        m.text = "This line is plain.\n\nThis line is happy."
        m.split()
        await until(10) { m.page == .parts && m.work?.title == "Duygu denemesi" && m.parts.count == 2 }
        check("Split into parts opens the parts without generating", m.alert == nil && !m.isGenerating
              && m.parts.map(\.status) == [.waiting, .waiting] && m.work?.ready == 0 && m.history.count == entries,
              m.alert ?? "\(m.parts.map(\.status.rawValue))")
        check("the work offers the voice's emotions", m.workStyles.map(\.key) == ["mutlu"] && !m.canMerge && m.canGenerateMissing)
        guard m.parts.count == 2 else { return }
        m.setStyle(m.parts[1], "mutlu")
        await until(10) { m.parts[1].style == "mutlu" }
        check("a part takes an emotion", m.parts[1].style == "mutlu" && m.styleName(m.parts[1]) == "Mutlu" && m.styleName(m.parts[0]) == L("Main voice", "Ana ses"))
        m.generateMissing()
        await until(10) { m.isGenerating }
        await until(300) { !m.isGenerating }
        await until(10) { m.work?.ready == 2 }
        check("both parts are generated, one with the emotion recording", m.alert == nil && m.parts.map(\.status) == [.ready, .ready]
              && m.log.contains { $0.contains("Mutlu") && $0.hasSuffix("This line is happy.") } && m.canMerge,
              m.alert ?? m.log.suffix(3).joined(separator: " | "))
        let old = m.parts[1].path
        m.setStyle(m.parts[1], "")
        await until(10) { m.parts[1].status == .waiting }
        check("changing the emotion asks for that part again", m.parts[1].status == .waiting && m.parts[0].status == .ready
              && !FileManager.default.fileExists(atPath: old) && !m.canMerge)

        // Clean up (the views ask first; these are the confirmed actions)
        await m.removeStyle(StyleRef(voice: styled, style: style))
        check("a removed emotion leaves the voice", m.voices.first { $0.slug == voice.slug }?.styles.isEmpty == true && m.workStyles.isEmpty)
        if let w = m.work { await m.removeWork(w) }
        if let v = m.voices.first(where: { $0.slug == voice.slug }) { await m.removeVoice(v) }
        m.lastNote = ""
        m.page = .generate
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
              m.voiceForm?.error?.isEmpty == false && m.voiceForm?.error?.contains(unexpected) == false
              && m.voices.count == start + files.count,
              m.voiceForm?.error ?? "nil")
        m.closeVoiceForm()
        check("Cancel closes the window", m.voiceForm == nil)

        // S-009 without a microphone: a recording under 6 s cannot be saved
        check("recording rules: 5 s no, 6 s yes", !VoiceRules.canSaveRecording(seconds: 5) && VoiceRules.canSaveRecording(seconds: 6))
        m.openVoiceForm(source: .microphone)
        m.useRecording()
        check("no recording leaves Save off", m.voiceForm?.canSave == false)
        let tooShort = FileManager.default.temporaryDirectory.appending(path: "ses-kayit-selftest-kisa.wav")
        try? FileManager.default.copyItem(at: wav, to: tooShort)
        m.recorder.simulateFinished(file: tooShort, seconds: 4)
        check("a 4 s recording leaves Save off", m.voiceForm?.path.isEmpty == true && m.voiceForm?.canSave == false)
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
        check("Listen plays the reference", m.playingVoice == v.slug && m.isPreviewPlaying)
        m.previewVoice(v)
        check("second press stops it", m.playingVoice == nil)
        for voice in m.voices where names.contains(voice.name) {
            m.voiceToRemove = voice
            await m.removeVoice(voice)
        }
        check("removed voices leave the list", m.voices.count == start && m.voiceToRemove == nil, "\(m.voices.count)")
        check("removing the selected voice falls back to the built-in voice", m.voiceSlug.isEmpty, m.voiceSlug)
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

    /// S-015, S-016: saved texts, files, statistics.
    private static func textChecks(_ m: AppModel) async {
        m.page = .generate
        m.text = "Hello there.\n\nThis is the second paragraph of the self test."
        let stats = Format.stats(words: 11, chunks: 2, minutes: 0)      // "11 words · 2 parts · less than 1 minute"
        let counts = String(stats[..<(stats.range(of: " · ", options: .backwards)?.upperBound ?? stats.endIndex)])
        await until(5) { m.textStats.hasPrefix(counts) }
        check("statistics appear after typing stops", m.textStats.hasPrefix(counts), m.textStats)

        m.project = "Selftest metni"
        await m.saveText()
        check("Save Text stores it under the project name", m.texts.contains("Selftest metni")
              && m.textNote == L("Saved “Selftest metni”.", "“Selftest metni” kaydedildi."),
              "\(m.texts) \(m.textNote)")
        m.text = "something else"
        m.project = "Başka"
        await m.loadText("Selftest metni")
        check("a saved text fills the text and the project", m.text.hasPrefix("Hello there.") && m.project == "Selftest metni",
              m.project)
        await m.removeText("Selftest metni")
        check("a saved text can be deleted", !m.texts.contains("Selftest metni"))

        let dir = Paths.data.deletingLastPathComponent().appending(path: "SesStudyosu-self-texts")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let txt = dir.appending(path: "Bölüm 3.txt"), md = dir.appending(path: "notlar.md")
        try? "Chapter three.".write(to: txt, atomically: true, encoding: .utf8)
        try? "# Notlar\nSome notes.".write(to: md, atomically: true, encoding: .utf8)
        m.openTextFile(txt)
        check(".txt opens with its name as the project", m.text == "Chapter three." && m.project == "Bölüm 3")
        m.openTextFile(md)
        check(".md opens too", m.text.hasPrefix("# Notlar") && m.project == "notlar")
        try? FileManager.default.removeItem(at: dir)
    }

    /// S-017, S-019: settings are stored by the engine; importing twice makes no duplicates.
    private static func settingsChecks(_ m: AppModel) async {
        m.settings.seed = 7
        m.settings.pauseLong = 1500
        m.settingsChanged()
        try? await Task.sleep(for: .seconds(1))
        m.settings = GenerationSettings()
        await m.loadSettings()
        check("settings are saved and loaded back", m.settings.seed == 7 && m.settings.pauseLong == 1500, "\(m.settings)")
        m.resetSettings()
        try? await Task.sleep(for: .seconds(1))
        await m.loadSettings()
        check("Defaults restores the defaults", m.settings == GenerationSettings())

        // an old Python-version folder: one voice, one text, one output
        let old = Paths.data.deletingLastPathComponent().appending(path: "SesStudyosu-self-old")
        try? FileManager.default.removeItem(at: old)
        for sub in ["sesler", "metinler", "ciktilar"] {
            try? FileManager.default.createDirectory(at: old.appending(path: sub), withIntermediateDirectories: true)
        }
        let aiff = old.appending(path: "ref.aiff")
        await run("/usr/bin/say", ["-o", aiff.path, "An old voice from the first version of the studio, long enough to keep."])
        await run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", aiff.path, old.appending(path: "sesler/eski.wav").path])
        await run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", aiff.path, old.appending(path: "ciktilar/eski-cikti.wav").path])
        try? #"{"eski-ses": {"name": "Eski ses", "lang": "en", "note": "", "seconds": 5, "created": "2025-01-01 10:00", "file": "eski.wav"}}"#
            .write(to: old.appending(path: "sesler/sesler.json"), atomically: true, encoding: .utf8)
        try? "Old text.".write(to: old.appending(path: "metinler/Eski metin.txt"), atomically: true, encoding: .utf8)
        try? #"[{"file": "eski-cikti.wav", "project": "Eski çıktı", "voice": "Eski ses", "lang": "en", "model": "standart", "seconds": 5, "words": 14, "created": "2025-01-02 11:00"}]"#
            .write(to: old.appending(path: "ciktilar/gecmis.json"), atomically: true, encoding: .utf8)

        await m.importLibrary(old)
        check("import reports what it moved", m.importNote == Format.imported(voices: 1, texts: 1, outputs: 1), m.importNote)
        check("imported items show in the lists", m.voices.contains { $0.name == "Eski ses" } && m.texts.contains("Eski metin")
              && m.history.contains { $0.project == "Eski çıktı" })
        let counts = (m.voices.count, m.texts.count, m.history.count)
        await m.importLibrary(old)
        check("importing the same folder again adds nothing", (m.voices.count, m.texts.count, m.history.count) == counts
              && m.importNote == Format.imported(voices: 0, texts: 0, outputs: 0), m.importNote)
        if let v = m.voices.first(where: { $0.name == "Eski ses" }) { await m.removeVoice(v) }
        if let e = m.history.first(where: { $0.project == "Eski çıktı" }) { await m.removeEntry(e) }
        await m.removeText("Eski metin")
        try? FileManager.default.removeItem(at: old)
    }

    /// S-020: only a package signed with the release certificate passes; an ad hoc copy does not.
    private static func updaterChecks() async {
        let me = Bundle.main.bundleURL
        let signedOK = (try? Updater.verify(me)) != nil
        if signedOK {
            check("the installed app passes the updater's signature rule", true)
        } else {
            print("SKIP updater signature: this build is not signed with Missing Code Signing")
        }
        let copy = Paths.data.deletingLastPathComponent().appending(path: "SesStudyosu-self-adhoc.app")
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: me, to: copy)
        await run("/usr/bin/codesign", ["--force", "--sign", "-", copy.path])
        var message = ""
        do { try Updater.verify(copy) } catch { message = error.localizedDescription }
        check("an ad hoc signed package is refused", message.contains(L("different certificate", "farklı bir sertifikayla")) || message.contains(L("not valid", "geçersiz")), message)
        try? FileManager.default.removeItem(at: copy)
        check("version compare follows Missing", Version.isNewer("2.10.0", than: "2.9.3"))
    }

    /// S-012 – S-014 on the entry the generation checks just made.
    private static func historyChecks(_ m: AppModel) async {
        guard let e = m.history.first else { return }
        check("the entry's file exists for Finder and dragging", FileManager.default.fileExists(atPath: e.path), e.path)
        check("the entry knows its voice, language, model and words", !e.lang.isEmpty && !e.model.isEmpty && e.words > 0)
        let made = m.text
        m.text = ""
        m.project = ""
        await m.openText(of: e)
        check("Open its text puts the text and project on Generate", m.text == made && m.project == e.project && m.page == .generate,
              "\(m.project) / \(m.text.prefix(30))")
        m.select(e)
        m.player.toggle()
        let before = m.history.count
        m.entryToRemove = e
        await m.removeEntry(e)
        check("Delete removes the entry and stops playback", m.history.count == before - 1 && m.player.entry == nil && !m.player.isPlaying,
              "\(m.history.count)")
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
                    check("second crash shows an error", msg.contains(L("twice", "iki kez")), msg)
                } else {
                    check("second crash shows an error", false, "\(m.phase)")
                }
            }
        }
        done()
    }

    /// What the app puts in front of an engine error that is not of kind "user".
    private static var unexpected: String { L("Unexpected error", "Beklenmeyen hata") }

    /// Settings > General > Language: the window, the menus and the formatters change at once and
    /// change back; the engine is told (an engine without `language.set` must not break anything).
    private static func languageChecks(_ m: AppModel) async {
        let first = Language.current
        let other: Language = first == .en ? .tr : .en
        let title = { SidebarPage.generate.title }
        let menu = { NSApp.mainMenu?.items.map(\.title) ?? [] }
        let names = [Language.en: ("Generate", "Voiceover", "Today"), .tr: ("Seslendir", "Seslendirme", "Bugün")]
        let today = String(ISO8601DateFormatter.string(from: .now, timeZone: .current, formatOptions: [.withFullDate]))
        m.project = ProjectName.standard()
        check("the app starts in the chosen language", title() == names[first]!.0 && ProjectName.standard() == names[first]!.1, title())

        m.setLanguage(other)
        try? await Task.sleep(for: .seconds(1.5))
        check("switching the language changes the page title", title() == names[other]!.0 && Language.current == other, title())
        check("the menu bar follows the language", menu().contains(names[other]!.1), menu().joined(separator: ", "))
        check("formatters follow the language", Days.title(today) == names[other]!.2
              && Format.size(3_200_000_000) == (other == .tr ? "3,2 GB" : "3.2 GB"), Days.title(today))
        check("the unnamed project follows the language", m.project == names[other]!.1 && ProjectName.forEngine(m.project).isEmpty, m.project)
        check("the status line follows the language", m.statusLine == EngineStatus.ready.text(device: m.deviceName), m.statusLine)
        check("the engine still answers after the switch", m.phase == .ready && m.languages.count > 5 && m.models.count == 3 && m.alert == nil,
              "\(m.phase) \(m.languages.count) \(m.alert ?? "")")
        let otherNames = m.languages.map(\.name)

        m.setLanguage(first)
        try? await Task.sleep(for: .seconds(1.5))
        check("switching back restores the first language", title() == names[first]!.0 && menu().contains(names[first]!.1)
              && m.project == names[first]!.1, "\(title()) | \(menu().joined(separator: ", "))")
        // The engine half of the contract: language names come back in the new language.
        // An engine that does not know language.set yet keeps one language; that is reported, not failed.
        if m.languages.map(\.name) == otherNames {
            print("INFO engine language: the engine's names did not change with language.set (engine side not there yet?)")
        } else {
            check("the engine's language names follow the language", true)
        }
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
