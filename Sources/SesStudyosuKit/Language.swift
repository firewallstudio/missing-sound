import Foundation
import Observation

/// The app's two languages. English is the default; Turkish is chosen in Settings > General.
public enum Language: String, CaseIterable, Sendable, Identifiable {
    case en, tr

    public var id: String { rawValue }

    /// The language's own name, the same in both languages.
    public var name: String {
        switch self {
        case .en: "English"
        case .tr: "Türkçe"
        }
    }

    public var locale: Locale { Locale(identifier: self == .tr ? "tr_TR" : "en_US") }

    /// One of two texts written side by side: `lang.pick("Save", "Kaydet")`.
    public func pick(_ en: String, _ tr: String) -> String { self == .tr ? tr : en }

    // MARK: The current language

    public static let defaultsKey = "app.language"
    public static let envKey = "APP_LANG"

    /// The language every `L(...)` reads. Setting it redraws SwiftUI views that read it.
    public static var current: Language {
        get { LanguageStore.shared.current }
        set { LanguageStore.shared.current = newValue }
    }

    /// APP_LANG wins (tests, snapshots), then the stored choice, then English.
    public static func resolve(env: String?, stored: String?) -> Language {
        if let l = parse(env) { return l }
        return parse(stored) ?? .en
    }

    /// "tr", "TR", "tr_TR" -> .tr; anything else that is not a language -> nil.
    public static func parse(_ s: String?) -> Language? {
        guard let s = s?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        return Language(rawValue: String(s.prefix(2)))
    }

    /// True when APP_LANG pins the language: choices made in such a run are not stored.
    public static var isPinned: Bool { parse(ProcessInfo.processInfo.environment[envKey]) != nil }

    /// Makes `language` current and remembers it for the next launch.
    public static func select(_ language: Language, defaults: UserDefaults = .standard) {
        current = language
        if !isPinned { defaults.set(language.rawValue, forKey: defaultsKey) }
    }
}

/// Holds the current language. Observable without the macro, and safe to read from any thread
/// (error texts are made off the main thread too).
public final class LanguageStore: Observable, @unchecked Sendable {
    public static let shared = LanguageStore(
        Language.resolve(env: ProcessInfo.processInfo.environment[Language.envKey],
                         stored: UserDefaults.standard.string(forKey: Language.defaultsKey)))

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var value: Language

    public init(_ language: Language) { value = language }

    public var current: Language {
        get {
            registrar.access(self, keyPath: \.current)
            return lock.withLock { value }
        }
        set {
            guard newValue != lock.withLock({ value }) else { return }
            registrar.withMutation(of: self, keyPath: \.current) { lock.withLock { value = newValue } }
        }
    }
}

/// The text in the current language. Both texts stand at the call site: `L("Save", "Kaydet")`.
public func L(_ en: String, _ tr: String) -> String { Language.current.pick(en, tr) }

/// The project name a new text starts with. It means "no name": the engine then titles the
/// work with the text's first words. Both languages' names count, in either language.
public enum ProjectName {
    public static func standard(_ lang: Language = .current) -> String { lang.pick("Voiceover", "Seslendirme") }

    public static func isStandard(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        return n.isEmpty || Language.allCases.contains { standard($0).lowercased() == n }
    }

    /// What `generate.start` and `works.create` get: empty for "no name".
    public static func forEngine(_ name: String) -> String { isStandard(name) ? "" : name }
}
