import Foundation

/// Geçmiş grouped by day, newest day first (S-025).
public struct DayGroup<Item>: Identifiable {
    /// "2026-12-04"
    public let key: String
    public let items: [Item]
    public var id: String { key }
}

public enum Days {
    /// Groups items by the day part of their "yyyy-MM-dd HH:mm" stamp, keeping the given order.
    public static func group<Item>(_ items: [Item], created: (Item) -> String) -> [DayGroup<Item>] {
        var order: [String] = []
        var byDay: [String: [Item]] = [:]
        for item in items {
            let key = String(created(item).prefix(10))
            if byDay[key] == nil { order.append(key) }
            byDay[key, default: []].append(item)
        }
        return order.map { DayGroup(key: $0, items: byDay[$0] ?? []) }
    }

    /// "Today", "Yesterday", "December 3" (this year) or "December 3, 2025";
    /// Turkish "Bugün", "Dün", "3 Aralık", "3 Aralık 2025".
    public static func title(_ key: String, today: Date = Date(), calendar: Calendar = .current, lang: Language = .current) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return key.isEmpty ? lang.pick("Unknown date", "Tarihi bilinmeyen") : key
        }
        let start = calendar.startOfDay(for: today)
        let days = calendar.dateComponents([.day], from: date, to: start).day ?? 0
        if days == 0 { return lang.pick("Today", "Bugün") }
        if days == 1 { return lang.pick("Yesterday", "Dün") }
        let months = lang == .tr
            ? ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
            : ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let name = months[max(0, min(11, parts[1] - 1))]
        let thisYear = parts[0] == calendar.component(.year, from: today)
        if lang == .tr { return thisYear ? "\(parts[2]) \(name)" : "\(parts[2]) \(name) \(parts[0])" }
        return thisYear ? "\(name) \(parts[2])" : "\(name) \(parts[2]), \(parts[0])"
    }
}
