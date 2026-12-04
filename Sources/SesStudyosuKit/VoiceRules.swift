import Foundation

/// Rules for reference recordings (engine: MIN_REF_SECONDS 6, MAX_REF_SECONDS 40).
public enum VoiceRules {
    public static let minSeconds = 6.0
    public static let maxSeconds = 40.0
    /// Files voices.add reads: soundfile directly, m4a/aac via afconvert.
    public static let extensions: Set<String> = ["wav", "mp3", "m4a", "flac", "aiff", "aif", "aac", "ogg"]

    public static func accepts(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    /// "Kaydet" turns on after the minimum length.
    public static func canSaveRecording(seconds: Double) -> Bool { seconds >= minSeconds }

    /// A voice name from a file name: "benim_sesim-2026.m4a" -> "Benim sesim 2026".
    public static func suggestedName(for url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        let words = base.split(separator: " ").map(String.init)
        guard let first = words.first else { return "" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst()).joined(separator: " ")
    }

    /// Level meter: AVAudioRecorder's average power in dB (-160...0) -> 0...1.
    public static func meterLevel(db: Float) -> Double {
        guard db.isFinite else { return 0 }
        return Double(max(0, min(1, (db + 50) / 50)))
    }
}
