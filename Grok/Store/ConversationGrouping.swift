import Foundation

/// Buckets the sidebar by recency. The section header carries real
/// information — when you last touched the chat — so it earns its place.
enum ConversationGrouping {
    enum Bucket: String, CaseIterable, Identifiable {
        case today = "Today"
        case yesterday = "Yesterday"
        case week = "Previous 7 days"
        case month = "Previous 30 days"
        case earlier = "Earlier"

        var id: String { rawValue }
        var title: String { rawValue }
    }

    static func bucket(for date: Date, now: Date, calendar: Calendar = .current) -> Bucket {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return .yesterday
        }
        let days = calendar.dateComponents([.day], from: date, to: now).day ?? 0
        if days < 7 { return .week }
        if days < 30 { return .month }
        return .earlier
    }

    /// Groups pre-sorted (newest first) items, preserving order and dropping
    /// empty buckets.
    static func group<Item>(
        _ items: [Item],
        now: Date,
        calendar: Calendar = .current,
        date: (Item) -> Date
    ) -> [(bucket: Bucket, items: [Item])] {
        var ordered: [Bucket] = []
        var table: [Bucket: [Item]] = [:]
        for item in items {
            let key = bucket(for: date(item), now: now, calendar: calendar)
            if table[key] == nil {
                table[key] = []
                ordered.append(key)
            }
            table[key]?.append(item)
        }
        return ordered.compactMap { key in
            guard let values = table[key], !values.isEmpty else { return nil }
            return (key, values)
        }
    }
}
