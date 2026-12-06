import Foundation

/// Display strings for numbers the app shows, in English or Turkish.
/// Every function takes the language; left out, it is the current one.
public enum Format {
    /// "12 / 144 parts", "12 / 144 parça"
    public static func parts(done: Int, total: Int, lang: Language = .current) -> String {
        "\(done) / " + lang.pick(count(total, "part", "parts"), "\(total) parça")
    }

    /// English plural: "1 part", "2 parts".
    public static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// "37%", Turkish "%37" (rounded down).
    public static func percent(_ fraction: Double, lang: Language = .current) -> String {
        let n = Int((max(0, fraction) * 100).rounded(.down))
        return lang.pick("\(n)%", "%\(n)")
    }

    /// "1:23", "24:05", "1:02:03"
    public static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "1:23 / 24:05"
    public static func position(_ current: Double, of total: Double) -> String { "\(clock(current)) / \(clock(total))" }

    /// "3.2 GB", "640 MB"; Turkish "3,2 GB"
    public static func size(_ bytes: Int64, lang: Language = .current) -> String {
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 1 { return decimal(gb, digits: 1, lang: lang) + " GB" }
        return "\(Int((Double(bytes) / 1_000_000).rounded())) MB"
    }

    /// "1.2 / 3.2 GB" (Turkish "1,2 / 3,2 GB"): downloaded and total in GB with one decimal.
    public static func download(_ done: Int64, of total: Int64, lang: Language = .current) -> String {
        "\(decimal(Double(done) / 1_000_000_000, digits: 1, lang: lang)) / \(decimal(Double(total) / 1_000_000_000, digits: 1, lang: lang)) GB"
    }

    /// "About 3 min left", "40 s left" (Turkish "Kalan yaklaşık 3 dk", "Kalan 40 sn"),
    /// nil while there is nothing to estimate yet.
    public static func remaining(_ seconds: Double?, lang: Language = .current) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 60 {
            let s = max(1, Int(seconds.rounded()))
            return lang.pick("\(s) s left", "Kalan \(s) sn")
        }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return lang.pick("About \(minutes) min left", "Kalan yaklaşık \(minutes) dk") }
        return lang.pick("About \(minutes / 60) h \(minutes % 60) min left", "Kalan yaklaşık \(minutes / 60) sa \(minutes % 60) dk")
    }

    /// "0.65", Turkish "0,65": a decimal point in English, a comma in Turkish, no grouping.
    public static func decimal(_ value: Double, digits: Int, lang: Language = .current) -> String {
        let f = NumberFormatter()
        f.locale = lang.locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// "1,100", Turkish "1.100": a whole number with the language's grouping.
    public static func integer(_ n: Int, lang: Language = .current) -> String {
        let f = NumberFormatter()
        f.locale = lang.locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    /// "24 s", Turkish "24 sn"
    public static func seconds(_ n: Int, lang: Language = .current) -> String { lang.pick("\(n) s", "\(n) sn") }
}

/// Estimates time left from chunk progress. Chunks served from the cache come
/// in a burst, so the rate counts only chunks made after the first fresh one.
public struct ETA: Sendable {
    private var start: Date?
    private var startDone = 0

    public init() {}

    public mutating func reset() { start = nil; startDone = 0 }

    /// Seconds left, or nil until two progress points exist.
    public mutating func update(done: Int, total: Int, now: Date = .now) -> Double? {
        guard let start else {
            self.start = now
            startDone = done
            return nil
        }
        let made = done - startDone
        let elapsed = now.timeIntervalSince(start)
        guard made > 0, elapsed > 0 else { return nil }
        return elapsed / Double(made) * Double(max(0, total - done))
    }
}

extension Format {
    /// "2.4 MB/s", "640 KB/s"; Turkish "2,4 MB/sn", "640 KB/sn"
    public static func speed(_ bytesPerSecond: Double, lang: Language = .current) -> String {
        let unit = lang.pick("s", "sn")
        let mb = bytesPerSecond / 1_000_000
        if mb >= 1 { return decimal(mb, digits: 1, lang: lang) + " MB/\(unit)" }
        return "\(Int((bytesPerSecond / 1_000).rounded())) KB/\(unit)"
    }
}

/// Download speed over the last few seconds, and time left from it.
/// A jump back in bytes (a restart) starts over.
public struct TransferRate: Sendable {
    private var samples: [(at: Date, bytes: Int64)] = []
    private let window: TimeInterval

    public init(window: TimeInterval = 6) { self.window = window }

    public mutating func reset() { samples = [] }

    /// Bytes per second, or nil until two samples a moment apart exist.
    @discardableResult
    public mutating func update(bytes: Int64, now: Date = .now) -> Double? {
        if let last = samples.last, bytes < last.bytes { samples = [] }
        samples.append((now, bytes))
        while samples.count > 2, now.timeIntervalSince(samples[0].at) > window { samples.removeFirst() }
        return rate
    }

    public var rate: Double? {
        guard let first = samples.first, let last = samples.last else { return nil }
        let dt = last.at.timeIntervalSince(first.at)
        guard dt >= 0.5 else { return nil }
        return Double(last.bytes - first.bytes) / dt
    }

    /// Seconds until `total` at the current rate.
    public func remaining(total: Int64) -> Double? {
        guard let rate, rate > 0, let last = samples.last else { return nil }
        return Double(max(0, total - last.bytes)) / rate
    }
}
