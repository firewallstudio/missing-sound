import Foundation

/// Turkish display strings for numbers the app shows.
public enum Format {
    /// "12 / 144 parça"
    public static func parts(done: Int, total: Int) -> String { "\(done) / \(total) parça" }

    /// "1:23", "24:05", "1:02:03"
    public static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "1:23 / 24:05"
    public static func position(_ current: Double, of total: Double) -> String { "\(clock(current)) / \(clock(total))" }

    /// "3,2 GB", "640 MB"
    public static func size(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 1 { return decimal(gb, digits: 1) + " GB" }
        return "\(Int((Double(bytes) / 1_000_000).rounded())) MB"
    }

    /// "1,2 / 3,2 GB" — downloaded and total in GB with one decimal.
    public static func download(_ done: Int64, of total: Int64) -> String {
        "\(decimal(Double(done) / 1_000_000_000, digits: 1)) / \(decimal(Double(total) / 1_000_000_000, digits: 1)) GB"
    }

    /// "Kalan yaklaşık 3 dk", "Kalan 40 sn", nil while there is nothing to estimate yet.
    public static func remaining(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 60 { return "Kalan \(max(1, Int(seconds.rounded()))) sn" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "Kalan yaklaşık \(minutes) dk" }
        return "Kalan yaklaşık \(minutes / 60) sa \(minutes % 60) dk"
    }

    static func decimal(_ value: Double, digits: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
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
