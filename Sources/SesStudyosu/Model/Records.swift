import Foundation
import SesStudyosuKit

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

    var id: String { slug }

    init(slug: String, name: String, lang: String, note: String = "", seconds: Double, created: String = "", path: String = "") {
        self.slug = slug; self.name = name; self.lang = lang; self.note = note; self.seconds = seconds
        self.created = created; self.path = path
    }

    init?(_ j: JSON) {
        guard let slug = j["slug"]?.string else { return nil }
        self.init(slug: slug, name: j["name"]?.string ?? slug, lang: j["lang"]?.string ?? "en",
                  note: j["note"]?.string ?? "", seconds: j["seconds"]?.double ?? 0, created: j["created"]?.string ?? "",
                  path: j["path"]?.string ?? "")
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

    var id: String { file }

    init(file: String, path: String, textPath: String = "", project: String, voice: String, lang: String,
         model: String, seconds: Double, words: Int, created: String, voiceSlug: String = "") {
        self.voiceSlug = voiceSlug
        self.file = file; self.path = path; self.textPath = textPath; self.project = project; self.voice = voice
        self.lang = lang; self.model = model; self.seconds = seconds; self.words = words; self.created = created
    }

    init?(_ j: JSON) {
        guard let file = j["file"]?.string else { return nil }
        self.init(file: file, path: j["path"]?.string ?? "", textPath: j["text_path"]?.string ?? "",
                  project: j["project"]?.string ?? file, voice: j["voice"]?.string ?? "", lang: j["lang"]?.string ?? "",
                  model: j["model"]?.string ?? "", seconds: j["seconds"]?.double ?? 0, words: j["words"]?.int ?? 0,
                  created: j["created"]?.string ?? "", voiceSlug: j["voice_slug"]?.string ?? "")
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

    var canSave: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty && !path.isEmpty }
}

enum SidebarPage: String, CaseIterable, Identifiable {
    case generate, voices, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generate: "Seslendir"
        case .voices: "Seslerim"
        case .history: "Geçmiş"
        }
    }

    var symbol: String {
        switch self {
        case .generate: "waveform"
        case .voices: "person.wave.2"
        case .history: "clock.arrow.circlepath"
        }
    }
}
