import Foundation

/// The five steps of engine/bootstrap.sh, in order.
public enum SetupStepID: String, CaseIterable, Sendable {
    case uv, python, venv, deps, verify

    public var title: String { title(.current) }

    public func title(_ lang: Language) -> String {
        switch self {
        case .uv: lang.pick("Installer", "Kurulum aracı")
        case .python: "Python"
        case .venv: lang.pick("Environment", "Çalışma ortamı")
        case .deps: lang.pick("Packages", "Paketler")
        case .verify: lang.pick("Check", "Doğrulama")
        }
    }
}

public enum SetupStepState: Sendable, Equatable {
    case waiting, running, done, failed
}

/// Progress of bootstrap.sh, built from its JSON lines.
public struct SetupProgress: Sendable, Equatable {
    public var states: [SetupStepID: SetupStepState] = Dictionary(uniqueKeysWithValues: SetupStepID.allCases.map { ($0, .waiting) })
    /// The step's own message ("Python 3.11 hazır", or the error text).
    public var messages: [SetupStepID: String] = [:]
    /// Last output line of the package step (pip/uv log).
    public var lastLog: String = ""
    /// Set when the run finished: the venv python path.
    public var pythonPath: String?
    /// True when bootstrap reported the runtime was already installed.
    public var skipped = false
    /// Package step, read from uv's output: "Resolved 110 packages", "Downloading torch (63.4MiB)",
    /// " Downloaded torch", " + torch==2.6.0".
    public var packages = PackageProgress()
    public var error: (step: SetupStepID, message: String)? {
        for s in SetupStepID.allCases where states[s] == .failed { return (s, messages[s] ?? "") }
        return nil
    }

    public init() {}

    public static func == (a: SetupProgress, b: SetupProgress) -> Bool {
        a.states == b.states && a.messages == b.messages && a.lastLog == b.lastLog
            && a.pythonPath == b.pythonPath && a.skipped == b.skipped && a.packages == b.packages
    }

    /// Applies one stdout line of bootstrap.sh. Ignores lines it cannot read.
    public mutating func apply(line: String) {
        guard let data = line.data(using: .utf8),
              let json = try? JSONDecoder().decode(JSON.self, from: data),
              let step = json["step"]?.string, let status = json["status"]?.string else { return }
        let message = json["message"]?.string ?? ""
        if step == "all" {
            if status == "skip" {
                skipped = true
                for s in SetupStepID.allCases { states[s] = .done }
            }
            if status == "done" {
                pythonPath = message
                for s in SetupStepID.allCases where states[s] != .failed { states[s] = .done }
            }
            return
        }
        guard let id = SetupStepID(rawValue: step) else { return }
        switch status {
        case "start":
            // Starting a step finishes every earlier one (some steps only say "skip").
            for s in SetupStepID.allCases {
                if s == id { break }
                if states[s] != .failed { states[s] = .done }
            }
            states[id] = .running
            messages[id] = message
        case "done", "skip":
            states[id] = .done
            messages[id] = message
        case "log":
            if !message.isEmpty { lastLog = message }
            if id == .deps { packages.apply(uvLine: message) }
        case "error":
            states[id] = .failed
            messages[id] = message
        default:
            break
        }
    }

    public var finished: Bool { pythonPath != nil }
}

/// Progress of `uv pip install`, from its plain output (no progress bars).
/// Downloads are 90% of the bar, by bytes; installing is the last 10%, by package count.
public struct PackageProgress: Sendable, Equatable {
    /// Packages uv resolved; 0 until it says so.
    public var resolved = 0
    /// Size of every download uv announced, and of those that finished.
    public var totalBytes: Int64 = 0
    public var doneBytes: Int64 = 0
    /// Announced downloads that have not finished, in announcement order.
    public var downloading: [String] = []
    public var installed = 0
    public var prepared = false
    private var sizes: [String: Int64] = [:]

    public init() {}

    public mutating func apply(uvLine raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("Resolved "), let n = Int(line.split(separator: " ")[1]) {
            resolved = n
        } else if line.hasPrefix("Downloading "), let open = line.lastIndex(of: "("), line.hasSuffix(")") {
            let name = String(line.dropFirst("Downloading ".count)[..<open]).trimmingCharacters(in: .whitespaces)
            let size = Self.bytes(String(line[line.index(after: open)..<line.index(before: line.endIndex)]))
            guard sizes[name] == nil else { return }
            sizes[name] = size
            totalBytes += size
            downloading.append(name)
        } else if line.hasPrefix("Downloaded ") {
            let name = String(line.dropFirst("Downloaded ".count)).trimmingCharacters(in: .whitespaces)
            if let i = downloading.firstIndex(of: name) {
                downloading.remove(at: i)
                doneBytes += sizes[name] ?? 0
            }
        } else if line.hasPrefix("Prepared ") {
            prepared = true
            downloading.removeAll()
            doneBytes = totalBytes
        } else if line.hasPrefix("+ ") {
            installed += 1
        }
    }

    /// 0...1, or nil before uv resolved anything.
    public var fraction: Double? {
        guard resolved > 0 else { return nil }
        let download = prepared ? 1 : (totalBytes > 0 ? Double(doneBytes) / Double(totalBytes) : 0)
        let install = min(1, Double(installed) / Double(resolved))
        return min(1, download * 0.9 + install * 0.1)
    }

    /// "37% · 112 MB / 300 MB", or "95% · 104 / 110 packages installed" while installing
    /// (Turkish: "%95 · 104 / 110 paket kuruldu").
    public var summary: String? { summary(.current) }

    public func summary(_ lang: Language) -> String? {
        guard let f = fraction else { return nil }
        let pct = Format.percent(f, lang: lang)
        if prepared || (totalBytes > 0 && downloading.isEmpty && installed > 0) {
            return "\(pct) · \(installed) / " + lang.pick("\(Format.count(resolved, "package", "packages")) installed", "\(resolved) paket kuruldu")
        }
        guard totalBytes > 0 else { return "\(pct) · " + lang.pick(Format.count(resolved, "package", "packages"), "\(resolved) paket") }
        return "\(pct) · \(Format.size(doneBytes, lang: lang)) / \(Format.size(totalBytes, lang: lang))"
    }

    /// "1.2KiB", "63.4MiB", "1.1GiB" -> bytes.
    static func bytes(_ s: String) -> Int64 {
        let units: [(String, Double)] = [("GiB", 1_073_741_824), ("MiB", 1_048_576), ("KiB", 1024), ("B", 1)]
        for (u, m) in units where s.hasSuffix(u) {
            return Int64((Double(s.dropLast(u.count)) ?? 0) * m)
        }
        return 0
    }
}
