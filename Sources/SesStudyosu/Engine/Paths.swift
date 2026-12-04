import Foundation

/// Where things live (docs/HANDOFF.md, "Mimari").
///
///   ~/Library/Application Support/SesStudyosu/runtime    bootstrap.sh: uv, Python, packages
///   ~/Library/Application Support/SesStudyosu/modeller   HF_HOME: model files
///   ~/Library/Application Support/SesStudyosu/           SES_KLASOR: voices, texts, outputs, cache
///   ~/Library/Logs/SesStudyosu/engine.log                engine stderr
///
/// APP_DATA=<dir in /tmp> moves the user data (tests, snapshots). APP_RUNTIME and
/// APP_MODELS move the runtime and models, so tests can reuse an installed runtime.
enum Paths {
    private static let env = ProcessInfo.processInfo.environment

    static var support: URL {
        URL.applicationSupportDirectory.appending(path: "SesStudyosu", directoryHint: .isDirectory)
    }

    /// True when APP_DATA points somewhere else (tests, snapshots).
    static var isOverridden: Bool { !(env["APP_DATA"] ?? "").isEmpty }

    static var data: URL {
        if let p = env["APP_DATA"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return support
    }

    static var runtime: URL {
        if let p = env["APP_RUNTIME"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return support.appending(path: "runtime", directoryHint: .isDirectory)
    }

    static var models: URL {
        if let p = env["APP_MODELS"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return support.appending(path: "modeller", directoryHint: .isDirectory)
    }

    static var python: URL { runtime.appending(path: "venv/bin/python") }

    /// The engine inside the app bundle (build.sh copies it there).
    static var engine: URL {
        if let p = env["APP_ENGINE"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return Bundle.main.resourceURL!.appending(path: "engine", directoryHint: .isDirectory)
    }

    static var log: URL {
        let dir = URL.libraryDirectory.appending(path: "Logs/SesStudyosu", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: isOverridden ? "engine-test.log" : "engine.log")
    }
}
