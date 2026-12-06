import Foundation
import SesStudyosuKit

/// One emotion of a cloned voice: its own reference recording ("Mutlu"), S-028.
struct VoiceStyle: Identifiable, Hashable {
    let key: String
    let name: String
    var seconds: Double = 0
    var path = ""

    var id: String { key }

    init(key: String, name: String, seconds: Double = 0, path: String = "") {
        self.key = key; self.name = name; self.seconds = seconds; self.path = path
    }

    init?(_ j: JSON) {
        guard let key = j["key"]?.string else { return nil }
        self.init(key: key, name: j["name"]?.string ?? key, seconds: j["seconds"]?.double ?? 0, path: j["path"]?.string ?? "")
    }
}

/// A cloned voice (voices.list).
struct Voice: Identifiable, Hashable {
    let slug: String
    let name: String
    let lang: String
    let note: String
    let seconds: Double
    let created: String
    /// The trimmed reference WAV in the engine's data folder.
    let path: String
    /// Emotion recordings under this voice; a part with none of them uses the main recording.
    var styles: [VoiceStyle] = []

    var id: String { slug }

    init(slug: String, name: String, lang: String, note: String = "", seconds: Double, created: String = "", path: String = "",
         styles: [VoiceStyle] = []) {
        self.slug = slug; self.name = name; self.lang = lang; self.note = note; self.seconds = seconds
        self.created = created; self.path = path; self.styles = styles
    }

    init?(_ j: JSON) {
        guard let slug = j["slug"]?.string else { return nil }
        self.init(slug: slug, name: j["name"]?.string ?? slug, lang: j["lang"]?.string ?? "en",
                  note: j["note"]?.string ?? "", seconds: j["seconds"]?.double ?? 0, created: j["created"]?.string ?? "",
                  path: j["path"]?.string ?? "", styles: (j["styles"]?.array ?? []).compactMap(VoiceStyle.init))
    }
}

/// One finished generation (history.list, generate.done).
struct Entry: Identifiable, Hashable {
    let file: String
    let path: String
    let textPath: String
    let project: String
    let voice: String
    var voiceSlug = ""
    let lang: String
    let model: String
    let seconds: Double
    let words: Int
    let created: String
    /// The name shown in Geçmiş: the project, or the text's first words when none was given (S-025).
    var title = ""

    var id: String { file }

    init(file: String, path: String, textPath: String = "", project: String, voice: String, lang: String,
         model: String, seconds: Double, words: Int, created: String, voiceSlug: String = "", title: String = "") {
        self.voiceSlug = voiceSlug
        self.title = title.isEmpty ? project : title
        self.file = file; self.path = path; self.textPath = textPath; self.project = project; self.voice = voice
        self.lang = lang; self.model = model; self.seconds = seconds; self.words = words; self.created = created
    }

    init?(_ j: JSON) {
        guard let file = j["file"]?.string else { return nil }
        self.init(file: file, path: j["path"]?.string ?? "", textPath: j["text_path"]?.string ?? "",
                  project: j["project"]?.string ?? file, voice: j["voice"]?.string ?? "", lang: j["lang"]?.string ?? "",
                  model: j["model"]?.string ?? "", seconds: j["seconds"]?.double ?? 0, words: j["words"]?.int ?? 0,
                  created: j["created"]?.string ?? "", voiceSlug: j["voice_slug"]?.string ?? "",
                  title: j["title"]?.string ?? "")
    }
}

/// A text's parts before they are merged (works.list, works.get; S-024).
struct Work: Identifiable, Hashable {
    let id: String
    let title: String
    let created: String
    let voice: String
    var voiceSlug = ""
    var model = ""
    let lang: String
    var total: Int
    var ready: Int
    var failed: Int
    var seconds: Double
    /// The output file of the last merge, empty when a part changed since.
    var merged: String

    init(id: String, title: String, created: String, voice: String = "", lang: String = "en", total: Int, ready: Int,
         failed: Int = 0, seconds: Double = 0, merged: String = "", voiceSlug: String = "", model: String = "") {
        self.voiceSlug = voiceSlug; self.model = model
        self.id = id; self.title = title; self.created = created; self.voice = voice; self.lang = lang
        self.total = total; self.ready = ready; self.failed = failed; self.seconds = seconds; self.merged = merged
    }

    init?(_ j: JSON) {
        guard let id = j["id"]?.string else { return nil }
        self.init(id: id, title: j["title"]?.string ?? id, created: j["created"]?.string ?? "", voice: j["voice"]?.string ?? "",
                  lang: j["lang"]?.string ?? "", total: j["total"]?.int ?? 0, ready: j["ready"]?.int ?? 0,
                  failed: j["failed"]?.int ?? 0, seconds: j["seconds"]?.double ?? 0, merged: j["merged"]?.string ?? "",
                  voiceSlug: j["voice_slug"]?.string ?? "", model: j["model"]?.string ?? "")
    }
}

/// One part of a work: its text, and its audio once generated.
struct Part: Identifiable, Hashable {
    enum Status: String { case ready = "hazir", waiting = "bekliyor", failed = "hata" }
    let index: Int
    var text: String
    var pause: String
    var status: Status
    var seconds: Double
    var path: String
    var error: String
    /// The key of the voice's emotion this part is read with; empty for the main recording.
    var style = ""

    var id: Int { index }

    init(index: Int, text: String, pause: String = "cumle", status: Status = .ready, seconds: Double = 0, path: String = "",
         error: String = "", style: String = "") {
        self.style = style
        self.index = index; self.text = text; self.pause = pause; self.status = status; self.seconds = seconds
        self.path = path; self.error = error
    }

    init?(_ j: JSON) {
        guard let index = j["index"]?.int else { return nil }
        self.init(index: index, text: j["text"]?.string ?? "", pause: j["pause"]?.string ?? "cumle",
                  status: Status(rawValue: j["status"]?.string ?? "") ?? .waiting, seconds: j["seconds"]?.double ?? 0,
                  path: j["path"]?.string ?? "", error: j["error"]?.string ?? "", style: j["style"]?.string ?? "")
    }
}

/// Download state of one model kind (models.status).
struct ModelStatus: Identifiable, Hashable {
    let kind: String
    let name: String
    let downloaded: Bool
    let bytesOnDisk: Int64
    let approxBytes: Int64

    var id: String { kind }

    init(kind: String, name: String, downloaded: Bool, bytesOnDisk: Int64, approxBytes: Int64) {
        self.kind = kind; self.name = name; self.downloaded = downloaded; self.bytesOnDisk = bytesOnDisk; self.approxBytes = approxBytes
    }

    init?(_ j: JSON) {
        guard let kind = j["kind"]?.string else { return nil }
        self.init(kind: kind, name: j["name"]?.string ?? kind, downloaded: j["downloaded"]?.bool ?? false,
                  bytesOnDisk: Int64(j["bytes_on_disk"]?.double ?? 0), approxBytes: Int64(j["approx_bytes"]?.double ?? 0))
    }
}

struct Choice: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Mirrors core.resolve_model: any language but English uses the multilingual model.
func resolveModel(_ choice: String, lang: String) -> String {
    if lang != "en" { return "cokdilli" }
    return choice == "otomatik" ? "standart" : choice
}

/// What the engine is doing, for the line at the bottom of the sidebar.
enum EngineStatus: Equatable {
    case checking, starting, ready, restarted, restarting, failed

    func text(device: String) -> String {
        switch self {
        case .checking: L("Checking the environment…", "Çalışma ortamı denetleniyor…")
        case .starting: L("Starting the voice engine…", "Ses motoru başlatılıyor…")
        case .ready: device.isEmpty ? L("Voice engine ready", "Ses motoru hazır") : L("Ready · \(device)", "Hazır · \(device)")
        case .restarted: L("The voice engine restarted", "Ses motoru yeniden başlatıldı")
        case .restarting: L("The voice engine stopped, restarting…", "Ses motoru kapandı, yeniden başlatılıyor…")
        case .failed: L("The voice engine is not running", "Ses motoru çalışmıyor")
        }
    }
}

/// The app's language also set as the app's macOS language, so the parts macOS writes itself
/// (the File, Edit and Window menus, open panels) follow at the next launch. Runs with APP_LANG leave it alone.
enum SystemLanguage {
    static func follow(_ language: Language) {
        guard !Language.isPinned, !Paths.isOverridden else { return }
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
    }
}

enum Phase: Equatable {
    /// bootstrap.sh is running, or failed (SetupProgress.error)
    case setup
    /// runtime ready, engine starting
    case starting
    case ready
    /// the engine died twice, or could not start
    case failed(String)
}

/// A running or finished generation, for the progress area.
struct Generation: Equatable {
    var job: String = ""
    var done = 0
    var total = 0
    var remaining: Double?
    var stopping = false
    var line = ""
    /// The work whose parts are being generated.
    var work = ""
    /// The part indexes this run generates, in order (empty: not known yet).
    var parts: [Int] = []
}

/// The model download sheet (S-003).
struct Download: Equatable {
    let kind: String
    let name: String
    var downloaded: Int64 = 0
    var total: Int64
    var running = false
    var stopped = false
    var error: String?
    /// Start generating when the download finishes.
    var thenGenerate = true
    /// Instead: generate these parts of the open work when the download finishes (empty: every part without audio).
    var thenParts: [Int]?
    /// "İndir" was pressed: the confirm window closes, progress shows bottom-left.
    var started = false
    /// Bytes per second over the last seconds, and seconds left at that speed.
    var speed: Double?
    var remaining: Double?

    var fraction: Double { total > 0 ? min(1, Double(downloaded) / Double(total)) : 0 }
}

/// The "Ses klonla" window (S-008, S-009).
struct VoiceForm: Equatable {
    enum Source: Equatable { case file, microphone }
    var source: Source = .file
    var name = ""
    var path = ""
    var lang = "en"
    var note = ""
    /// The engine's message (for example "Kayıt çok kısa"); the window stays open.
    var error: String?
    var saving = false
    /// Set when the window adds an emotion to this voice instead of cloning a new one (S-028).
    var styleOf: Voice?

    var canSave: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty && !path.isEmpty }
}

/// One emotion of one voice, for the delete confirmation.
struct StyleRef: Equatable {
    let voice: Voice
    let style: VoiceStyle
}

enum SidebarPage: String, CaseIterable, Identifiable {
    case generate, voices, parts, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generate: L("Generate", "Seslendir")
        case .voices: L("My Voices", "Seslerim")
        case .parts: L("Parts", "Parçalar")
        case .history: L("History", "Geçmiş")
        }
    }

    var symbol: String {
        switch self {
        case .generate: "waveform"
        case .voices: "person.wave.2"
        case .parts: "square.stack.3d.up"
        case .history: "clock.arrow.circlepath"
        }
    }
}
