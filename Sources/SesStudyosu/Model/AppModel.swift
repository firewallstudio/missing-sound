import AppKit
import AVFoundation
import Observation
import SesStudyosuKit

/// App-wide state. The engine holds the data; this keeps what the window shows.
@Observable
final class AppModel {
    // MARK: Engine and setup
    var phase: Phase = .starting
    var setup = SetupProgress()
    /// Package download speed during setup (bytes per second).
    var setupSpeed: Double?
    @ObservationIgnored private var setupRate = TransferRate(window: 15)
    var deviceName = ""
    var engineVersion = ""
    /// What the engine is doing; `statusLine` is its text in the current language.
    var status: EngineStatus = .starting
    var statusLine: String { status.text(device: deviceName) }

    // MARK: Data from the engine
    var languages: [Choice] = [Choice(id: "en", name: L("English", "İngilizce")), Choice(id: "tr", name: L("Turkish", "Türkçe"))]
    var modelChoices: [Choice] = [Choice(id: "otomatik", name: L("Automatic", "Otomatik"))]
    var voices: [Voice] = []
    var history: [Entry] = []
    var models: [ModelStatus] = []

    // MARK: Generate page
    var project = ProjectName.standard()
    /// The voice for generating, shared by Seslendir and Seslerim, remembered across launches (S-007).
    var voiceSlug = UserDefaults.standard.string(forKey: AppModel.voiceKey) ?? "" {
        didSet { UserDefaults.standard.set(voiceSlug, forKey: Self.voiceKey) }
    }
    var lang = "en"
    var modelKey = "otomatik"
    var text = "" {
        didSet { if text != oldValue { scheduleStats() } }
    }
    var generation: Generation? {
        // S-022: the Dock icon shows the progress while generating.
        didSet {
            guard !Snapshot.requested, generation?.done != oldValue?.done || (generation == nil) != (oldValue == nil) else { return }
            Notifier.dock(generation.map { $0.total > 0 ? Double($0.done) / Double($0.total) : 0 })
        }
    }
    /// The last generation's outcome, shown under the button ("Durduruldu…").
    var lastNote = ""
    var download: Download?
    @ObservationIgnored private var downloadRate = TransferRate()
    var alert: String?
    /// Engine log lines of the current or last generation (self-test, debugging).
    private(set) var log: [String] = []

    // MARK: Voices (S-007 – S-010)
    var voiceForm: VoiceForm?
    /// Names offered when adding an emotion to a voice (options.styles).
    var styleSuggestions = AppModel.standardStyles
    static var standardStyles: [String] {
        [L("Happy", "Mutlu"), L("Sad", "Üzgün"), L("Angry", "Kızgın"), L("Excited", "Heyecanlı"), L("Calm", "Sakin"), L("Whisper", "Fısıltı")]
    }
    var styleToRemove: StyleRef?
    /// The voice waiting for "Sil" to be confirmed.
    var voiceToRemove: Voice?
    /// The voice whose reference is playing.
    private(set) var playingVoice: String?
    let recorder = Recorder()
    private var reference: AVAudioPlayer?
    /// Test runs keep their choice apart from the real one.
    static var voiceKey: String { Paths.isOverridden ? "test.generate.voice" : "generate.voice" }

    // MARK: History and texts (S-011 – S-016)
    /// The entry waiting for "Sil" to be confirmed.
    var entryToRemove: Entry?
    /// Saved texts (`texts.list`), shown in the Metinler menu.
    var texts: [String] = []
    /// "3615 kelime · 144 parça · yaklaşık 24,1 dk", a moment after typing stops.
    var textStats = ""
    @ObservationIgnored var statsTask: Task<Void, Never>?
    /// Short confirmation under the text ("“Bölüm 1” kaydedildi").
    var textNote = ""

    // MARK: Parts (S-024) and history days (S-025)
    /// Works that hold parts, newest first (`works.list`).
    var works: [Work] = []
    /// The work shown on Parçalar, and its parts.
    var workID: String?
    var parts: [Part] = []
    /// Text edits not saved yet, by part index.
    var drafts: [Int: String] = [:]
    var workToRemove: Work?
    var merging = false
    /// Days folded shut in Geçmiş ("2026-12-04").
    var collapsedDays: Set<String> = []

    // MARK: Settings (S-017 – S-019)
    var settings = GenerationSettings()
    @ObservationIgnored var settingsTask: Task<Void, Never>?
    @ObservationIgnored var languageTask: Task<Void, Never>?
    var importNote = ""
    var importing = false

    // MARK: Navigation and playback
    var page: SidebarPage = .generate
    var selectedEntry: String?
    let player = Player()
    let updater = Updater()

    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Paths.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    private(set) var engine: EngineClient?
    private let bootstrap = BootstrapRunner()
    var eta = ETA()

    var isGenerating: Bool { generation != nil }
    var isBusy: Bool { generation != nil || download?.running == true }

    // MARK: Start-up (S-001, S-002)

    /// Runs bootstrap.sh, then starts the engine. Shows the setup screen
    /// only when bootstrap actually installs something.
    func launch() async {
        phase = .starting
        status = .checking
        let installed = FileManager.default.isExecutableFile(atPath: Paths.python.path)
        if !installed { phase = .setup }
        setup = SetupProgress()
        let result = await bootstrap.run { [weak self] p in
            guard let self else { return }
            self.setup = p
            if !p.packages.downloading.isEmpty || p.packages.doneBytes < p.packages.totalBytes {
                self.setupSpeed = self.setupRate.update(bytes: p.packages.doneBytes)
            } else {
                self.setupSpeed = nil
            }
            // A real install (not "skip") shows the setup screen.
            if !p.skipped, p.states.values.contains(.running) { self.phase = .setup }
        }
        setup = result
        guard result.finished, result.error == nil else {
            phase = .setup
            return
        }
        await startEngine()
    }

    func retrySetup() {
        Task { await launch() }
    }

    func startEngine() async {
        phase = .starting
        status = .starting
        let client = EngineClient()
        client.onEvent = { [weak self] name, body in self?.handle(event: name, body: body) }
        client.onFailure = { [weak self] message in
            guard let self else { return }
            self.generation = nil
            self.phase = .failed(message)
            self.status = .failed
        }
        client.onRestart = { [weak self] in
            guard let self else { return }
            self.generation = nil
            if self.download?.running == true { self.download?.running = false; self.download?.stopped = true }
            self.status = .restarted
            Task { await self.reloadAll() }
        }
        engine = client
        do {
            try await client.start()
        } catch {
            phase = .failed(L("The voice engine could not start: \(error.localizedDescription). Details: \(Paths.log.path)", "Ses motoru başlatılamadı: \(error.localizedDescription). Ayrıntılar: \(Paths.log.path)"))
            return
        }
        phase = .ready
        status = .ready
        await reloadAll()
        // ping loads torch: a few seconds, so after the lists
        Task { await self.refreshPing() }
    }

    func refreshPing() async {
        guard let r = try? await engine?.call("ping") else { return }
        deviceName = r["device_name"]?.string ?? ""
        engineVersion = r["engine_version"]?.string ?? ""
        status = .ready
    }

    func reloadAll() async {
        guard engine != nil else { return }
        await reloadOptions()
        await reloadVoices()
        await reloadHistory()
        await reloadWorks()
        await reloadModels()
        await reloadTexts()
        await loadSettings()
    }

    /// Language names, model names and emotion suggestions, in the app's language.
    func reloadOptions() async {
        guard let o = try? await engine?.call("options") else { return }
        if let s = o["styles"]?.array?.compactMap(\.string), !s.isEmpty { styleSuggestions = s }
        languages = (o["languages"]?.array ?? []).compactMap { j in
            j["code"]?.string.map { Choice(id: $0, name: j["name"]?.string ?? $0) }
        }
        modelChoices = (o["models"]?.array ?? []).compactMap { j in
            j["key"]?.string.map { Choice(id: $0, name: j["name"]?.string ?? $0) }
        }
    }

    // MARK: Language

    /// Settings > General > Language: the whole window and the menus change at once, and the
    /// engine is told so that what it names (languages, models, emotions, errors) follows.
    func setLanguage(_ language: Language) {
        guard language != Language.current else { return }
        let unnamed = ProjectName.isStandard(project)
        let suggested = styleSuggestions == Self.standardStyles
        let fallbackLanguages = engine == nil || phase != .ready
        Language.select(language)
        SystemLanguage.follow(language)
        if unnamed { project = ProjectName.standard() }
        if suggested { styleSuggestions = Self.standardStyles }
        if fallbackLanguages {
            languages = [Choice(id: "en", name: L("English", "İngilizce")), Choice(id: "tr", name: L("Turkish", "Türkçe"))]
            modelChoices = [Choice(id: "otomatik", name: L("Automatic", "Otomatik"))]
        }
        // Notes written in the old language would stay as they are
        lastNote = ""
        textNote = ""
        importNote = ""
        languageTask?.cancel()
        languageTask = Task { await self.tellEngineLanguage() }
    }

    /// `language.set`, then the lists whose names the engine writes. An engine that does not
    /// know the method yet answers with an error; the app goes on in its own language.
    func tellEngineLanguage() async {
        guard let engine, phase == .ready else { return }
        _ = try? await engine.call("language.set", ["lang": .string(Language.current.rawValue)])
        guard !Task.isCancelled else { return }
        await reloadOptions()
        await reloadModels()
        await refreshStats()
    }

    func reloadVoices() async {
        guard let r = try? await engine?.call("voices.list") else { return }
        voices = (r.array ?? []).compactMap(Voice.init)
        if !voiceSlug.isEmpty, !voices.contains(where: { $0.slug == voiceSlug }) { voiceSlug = "" }
    }

    func reloadHistory() async {
        guard let r = try? await engine?.call("history.list") else { return }
        history = (r.array ?? []).compactMap(Entry.init)
    }

    func reloadModels() async {
        guard let r = try? await engine?.call("models.status") else { return }
        models = (r.array ?? []).compactMap(ModelStatus.init)
    }

    func quit() {
        player.stop()
        engine?.shutdown()
    }

    // MARK: Generate (S-003, S-004, S-005)

    var canGenerate: Bool {
        phase == .ready && !isBusy && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var wordCount: Int { text.split(whereSeparator: { $0.isWhitespace }).count }

    /// "Seslendir": downloads the model first when it is missing.
    func generate() {
        guard canGenerate else { return }
        let kind = resolveModel(modelKey, lang: lang)
        if let m = models.first(where: { $0.kind == kind }), !m.downloaded {
            download = Download(kind: kind, name: m.name, downloaded: m.bytesOnDisk, total: m.approxBytes)
            return
        }
        startGeneration()
    }

    /// The Seslendir page as a job for `generate.start` and `works.create`.
    var jobParams: [String: JSON] {
        // No name in either language is sent empty: the engine then titles the work with the text's first words.
        ["text": .string(text), "project": .string(ProjectName.forEngine(project)),
         "voice": .string(voiceSlug), "lang": .string(lang), "model": .string(modelKey),
        ].merging(settings.params) { a, _ in a }
    }

    private func startGeneration() {
        guard let engine else { return }
        let params = jobParams
        lastNote = ""
        log = []
        eta.reset()
        generation = Generation(line: L("Starting…", "Başlatılıyor…"))
        Task {
            do {
                let r = try await engine.call("generate.start", params)
                generation?.job = r["job"]?.string ?? ""
            } catch {
                generation = nil
                alert = message(for: error)
            }
        }
    }

    func stop() {
        guard let engine else { return }
        if generation != nil { generation?.stopping = true }
        Task { _ = try? await engine.call("job.stop") }
    }

    // MARK: Model download (S-003)

    func startDownload() {
        guard let engine, var d = download else { return }
        d.running = true
        d.started = true
        d.stopped = false
        d.error = nil
        d.speed = nil
        d.remaining = nil
        download = d
        downloadRate.reset()
        Task {
            do {
                try await engine.call("models.download", ["kind": .string(d.kind)])
            } catch {
                download?.running = false
                download?.error = message(for: error)
            }
        }
    }

    func stopDownload() {
        Task { _ = try? await engine?.call("job.stop") }
    }

    func closeDownload() {
        if download?.running == true { stopDownload() }
        download = nil
    }

    // MARK: Voices

    /// Opens "Ses klonla", optionally with a file already chosen (drag and drop).
    func openVoiceForm(file: URL? = nil, source: VoiceForm.Source = .file) {
        recorder.reset()
        recorder.onFinished = { [weak self] in self?.useRecording() }
        var form = VoiceForm(source: source, lang: lang)
        if let file {
            form.path = file.path
            form.name = VoiceRules.suggestedName(for: file)
        }
        voiceForm = form
    }

    func closeVoiceForm() {
        recorder.reset()
        voiceForm = nil
    }

    /// Adds the voice; on success it is selected for generating, on an engine
    /// error the message shows in the window and the window stays open.
    func saveVoice() async {
        guard var form = voiceForm, form.canSave, let engine else { return }
        form.saving = true
        form.error = nil
        voiceForm = form
        if let voice = form.styleOf {
            do {
                try await engine.call("voices.add_style", ["slug": .string(voice.slug), "path": .string(form.path),
                                                           "name": .string(form.name.trimmingCharacters(in: .whitespaces))])
                await reloadVoices()
                recorder.reset()
                voiceForm = nil
            } catch {
                voiceForm?.saving = false
                voiceForm?.error = message(for: error)
            }
            return
        }
        do {
            let r = try await engine.call("voices.add", ["name": .string(form.name.trimmingCharacters(in: .whitespaces)),
                                                         "path": .string(form.path), "lang": .string(form.lang),
                                                         "note": .string(form.note)])
            await reloadVoices()
            if let slug = r["slug"]?.string { voiceSlug = slug }
            recorder.reset()
            voiceForm = nil
        } catch {
            voiceForm?.saving = false
            voiceForm?.error = message(for: error)
        }
    }

    /// The microphone recording becomes the form's file (S-009).
    func useRecording() {
        guard recorder.canSave, let file = recorder.file else { return }
        voiceForm?.path = file.path
    }

    /// "Duygu ekle" under a voice: the same window, saving an emotion recording for that voice (S-028).
    func openStyleForm(for voice: Voice) {
        recorder.reset()
        recorder.onFinished = { [weak self] in self?.useRecording() }
        voiceForm = VoiceForm(source: .file, lang: voice.lang, styleOf: voice)
    }

    func previewVoice(_ v: Voice) { preview(key: v.slug, path: v.path) }

    func styleKey(_ v: Voice, _ s: VoiceStyle) -> String { "\(v.slug)#\(s.key)" }
    func previewStyle(_ v: Voice, _ s: VoiceStyle) { preview(key: styleKey(v, s), path: s.path) }

    /// Runs after "Sil" is confirmed.
    func removeStyle(_ ref: StyleRef) async {
        styleToRemove = nil
        if playingVoice == styleKey(ref.voice, ref.style) { previewStyle(ref.voice, ref.style) }
        do {
            try await engine?.call("voices.remove_style", ["slug": .string(ref.voice.slug), "style": .string(ref.style.key)])
            await reloadVoices()
        } catch {
            alert = message(for: error)
        }
    }

    /// Plays a reference recording, or stops it when it is the one playing.
    private func preview(key: String, path: String) {
        if playingVoice == key {
            reference?.stop()
            playingVoice = nil
            return
        }
        player.stop()
        reference?.stop()
        reference = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
        playingVoice = reference?.play() == true ? key : nil
        let slug = playingVoice
        if let d = reference?.duration {
            Task {
                try? await Task.sleep(for: .seconds(d + 0.2))
                if self.playingVoice == slug, self.reference?.isPlaying != true { self.playingVoice = nil }
            }
        }
    }

    var isPreviewPlaying: Bool { reference?.isPlaying == true }

    /// "Sil" asks first (S-010); this runs after the confirmation.
    func removeVoice(_ v: Voice) async {
        voiceToRemove = nil
        if playingVoice == v.slug { previewVoice(v) }
        do {
            try await engine?.call("voices.remove", ["slug": .string(v.slug)])
            await reloadVoices()
        } catch {
            alert = message(for: error)
        }
    }

    // MARK: Events

    /// Internal so the self-test can feed events the engine would send.
    func handle(event name: String, body: JSON) {
        switch name {
        case "generate.log":
            let line = body["line"]?.string ?? ""
            generation?.line = line
            log.append(line)
            if log.count > 500 { log.removeFirst(log.count - 500) }
        case "generate.progress":
            let done = body["done"]?.int ?? 0, total = body["total"]?.int ?? 0
            generation?.done = done
            generation?.total = total
            generation?.remaining = eta.update(done: done, total: total)
        case "generate.work":
            if let id = body["work"]?.string { generationOpened(work: id) }
        case "generate.part":
            if let id = body["work"]?.string, let part = body["part"].flatMap(Part.init) { partFinished(work: id, part) }
        case "generate.done":
            let id = body["work"]?.string ?? generation?.work ?? ""
            generation = nil
            let failed = body["failed"]?.int ?? 0, ready = body["ready"]?.int ?? 0, total = body["total"]?.int ?? 0
            if let entry = body["entry"].flatMap(Entry.init) {
                // "Bitince kendiliğinden birleştir" is on: straight to Geçmiş.
                show(entry)
                Notifier.generationFinished(project: entry.title, seconds: entry.seconds, file: entry.file)
                Task { await reloadHistory(); await refreshWorkSummary() }
            } else {
                // Parts wait on Parçalar until the user merges them.
                page = .parts
                lastNote = failed > 0
                    ? L("\(Format.count(failed, "part", "parts")) could not be generated. Regenerate the red ones on Parts.", "\(failed) parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret.")
                    : L("\(Format.parts(done: ready, total: total)) ready. Listen, fix if needed, then Merge.", "\(Format.parts(done: ready, total: total)) hazır. Dinle, gerekirse düzelt, sonra Birleştir.")
                Notifier.partsFinished(title: works.first { $0.id == id }?.title ?? ProjectName.standard(), ready: ready, total: total)
                Task { await refreshWorkSummary(); await openWork(id.isEmpty ? workID : id) }
            }
        case "generate.stopped":
            let done = body["done"]?.int ?? 0, total = body["total"]?.int ?? 0
            let id = generation?.work ?? ""
            generation = nil
            lastNote = L("Stopped: \(Format.parts(done: done, total: total)) ready. You can generate the rest on Parts.", "Durduruldu: \(Format.parts(done: done, total: total)) hazır. Parçalar'da kalanları üretebilirsin.")
            Task { await refreshWorkSummary(); if !id.isEmpty { await openWork(id) } }
        case "generate.error":
            generation = nil
            let msg = body["message"]?.string ?? L("Unknown error", "Bilinmeyen hata")
            alert = body["kind"]?.string == "user" ? msg : L("Unexpected error: \(msg)", "Beklenmeyen hata: \(msg)")
        case "models.progress":
            download?.running = true
            download?.downloaded = Int64(body["downloaded"]?.double ?? 0)
            if let t = body["total"]?.double, t > 0 { download?.total = Int64(t) }
            if let d = download {
                download?.speed = downloadRate.update(bytes: d.downloaded)
                download?.remaining = downloadRate.remaining(total: d.total)
            }
        case "models.done":
            let then = download?.thenGenerate ?? false
            let parts = download?.thenParts
            download = nil
            Task {
                await reloadModels()
                if let parts { startParts(parts) } else if then { startGeneration() }
            }
        case "models.stopped":
            download?.running = false
            download?.stopped = true
            download?.speed = nil
        case "models.error":
            download?.running = false
            download?.speed = nil
            download?.error = body["message"]?.string ?? L("Download failed.", "İndirme başarısız.")
        case "engine.exited":
            status = .restarting
        default:
            break
        }
    }

    func message(for error: Error) -> String {
        if let e = error as? EngineError { return e.isUser ? e.message : L("Unexpected error: \(e.message)", "Beklenmeyen hata: \(e.message)") }
        return error.localizedDescription
    }
}
