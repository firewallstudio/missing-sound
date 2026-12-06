import Foundation

/// Version numbers for the updater (S-020), same rule as Missing's `Updater.isNewer`.
public enum Version {
    /// "2.10.0" > "2.9.3"; missing parts count as 0, a leading "v" is ignored.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// "v1.2.0" -> "1.2.0"
    public static func fromTag(_ tag: String) -> String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }

    static func parts(_ s: String) -> [Int] {
        fromTag(s).split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    }
}

/// Release notes on GitHub are English first, then the same list in Turkish under "## Türkçe"
/// (release.sh writes both). The app shows the part in its language; notes without the heading are shown whole.
public enum ReleaseNotes {
    public static let turkishHeading = "## Türkçe"

    public static func text(_ body: String, lang: Language = .current) -> String {
        lang == .tr ? turkish(body) : english(body)
    }

    /// Everything above "## Türkçe".
    public static func english(_ body: String) -> String {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == turkishHeading }) else {
            return body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return lines[..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func turkish(_ body: String) -> String {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == turkishHeading }) else {
            return body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return lines[(i + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
