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
