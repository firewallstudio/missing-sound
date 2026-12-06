import Foundation

/// Generation settings the engine stores (`settings.get` / `settings.set`, S-017).
/// Field names and defaults follow docs/ENGINE.md.
public struct GenerationSettings: Equatable, Sendable {
    public var exaggeration = 0.5
    public var cfg = 0.5
    public var temperature = 0.8
    public var seed = 0
    public var maxChars = 280
    public var pauseSentence = 220
    public var pausePara = 550
    public var pauseLong = 1100
    public var skipHeadings = true
    /// Merge the parts when they are all ready; off: the user merges on the Parçalar page (S-024).
    public var autoMerge = false

    public init() {}

    public init(json: JSON) {
        exaggeration = json["exaggeration"]?.double ?? exaggeration
        cfg = json["cfg"]?.double ?? cfg
        temperature = json["temperature"]?.double ?? temperature
        seed = json["seed"]?.int ?? seed
        maxChars = json["max_chars"]?.int ?? maxChars
        pauseSentence = json["pause_sentence"]?.int ?? pauseSentence
        pausePara = json["pause_para"]?.int ?? pausePara
        pauseLong = json["pause_long"]?.int ?? pauseLong
        skipHeadings = json["skip_headings"]?.bool ?? skipHeadings
        autoMerge = json["auto_merge"]?.bool ?? autoMerge
    }

    /// The fields for `settings.set` and `generate.start`.
    public var params: [String: JSON] {
        ["exaggeration": .number(exaggeration), "cfg": .number(cfg), "temperature": .number(temperature),
         "seed": .number(Double(seed)), "max_chars": .number(Double(maxChars)),
         "pause_sentence": .number(Double(pauseSentence)), "pause_para": .number(Double(pausePara)),
         "pause_long": .number(Double(pauseLong)), "skip_headings": .bool(skipHeadings),
         "auto_merge": .bool(autoMerge)]
    }
}

extension Format {
    /// "3615 words · 144 parts · about 24.1 min" from `text.stats` (S-016);
    /// Turkish "3615 kelime · 144 parça · yaklaşık 24,1 dk".
    public static func stats(words: Int, chunks: Int, minutes: Double, lang: Language = .current) -> String {
        let m = decimal(minutes, digits: 1, lang: lang)
        let time = minutes < 1 ? lang.pick("less than 1 minute", "1 dakikadan kısa") : lang.pick("about \(m) min", "yaklaşık \(m) dk")
        return "\(Format.words(words, lang: lang)) · " + lang.pick(count(chunks, "part", "parts"), "\(chunks) parça") + " · \(time)"
    }

    /// "63 words", "63 kelime"
    public static func words(_ n: Int, lang: Language = .current) -> String { lang.pick(count(n, "word", "words"), "\(n) kelime") }

    /// "3 generations", "3 üretim": finished outputs in Geçmiş.
    public static func generations(_ n: Int, lang: Language = .current) -> String {
        lang.pick(count(n, "generation", "generations"), "\(n) üretim")
    }

    /// "2 voices, 1 text, 5 generations imported" from `library.import` (S-019);
    /// Turkish "2 ses, 1 metin, 5 üretim aktarıldı".
    public static func imported(voices: Int, texts: Int, outputs: Int, lang: Language = .current) -> String {
        if voices + texts + outputs == 0 { return lang.pick("Found nothing new to import.", "Aktarılacak yeni bir şey bulunamadı.") }
        return lang.pick("\(count(voices, "voice", "voices")), \(count(texts, "text", "texts")), \(count(outputs, "generation", "generations")) imported",
                         "\(voices) ses, \(texts) metin, \(outputs) üretim aktarıldı")
    }
}
