import Foundation
import Testing
@testable import Grok

struct ConversationGroupingTests {
    private let now = Date(timeIntervalSince1970: 1_760_000_000)

    private func date(daysAgo: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!
    }

    @Test func todayBucket() {
        #expect(ConversationGrouping.bucket(for: now, now: now) == .today)
    }

    @Test func yesterdayBucket() {
        #expect(ConversationGrouping.bucket(for: date(daysAgo: 1), now: now) == .yesterday)
    }

    @Test func weekBucket() {
        #expect(ConversationGrouping.bucket(for: date(daysAgo: 4), now: now) == .week)
    }

    @Test func monthBucket() {
        #expect(ConversationGrouping.bucket(for: date(daysAgo: 20), now: now) == .month)
    }

    @Test func earlierBucket() {
        #expect(ConversationGrouping.bucket(for: date(daysAgo: 400), now: now) == .earlier)
    }

    @Test func groupingPreservesOrderAndDropsEmptyBuckets() {
        let dates = [now, date(daysAgo: 1), date(daysAgo: 3), date(daysAgo: 400)]
        let groups = ConversationGrouping.group(dates, now: now) { $0 }
        #expect(groups.map(\.bucket) == [.today, .yesterday, .week, .earlier])
        #expect(groups.allSatisfy { !$0.items.isEmpty })
    }

    @Test func sameBucketKeepsInputOrder() {
        let first = now
        let second = now.addingTimeInterval(-60)
        let groups = ConversationGrouping.group([first, second], now: now) { $0 }
        #expect(groups.count == 1)
        #expect(groups[0].items == [first, second])
    }

    @Test func emptyInputProducesNoGroups() {
        #expect(ConversationGrouping.group([Date](), now: now) { $0 }.isEmpty)
    }
}
