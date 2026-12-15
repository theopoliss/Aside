import Foundation
import Testing
@testable import Aside

struct JournalDatesTests {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 12))! }

    private func daysAgo(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: now)!
    }

    @Test(arguments: [
        (0, "Today"), (1, "Yesterday"), (2, "Previous 7 Days"), (7, "Previous 7 Days"),
        (8, "Previous 30 Days"), (30, "Previous 30 Days"), (40, "October"), (400, "October 2025"),
    ])
    func `entries are grouped by how long ago they were recorded`(days: Int, expected: String) {
        #expect(JournalDates.bucket(for: daysAgo(days), now: now, calendar: calendar) == expected)
    }

    @Test func `late last night counts as yesterday, not today`() {
        let lateLastNight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 23, minute: 50))!
        #expect(JournalDates.bucket(for: lateLastNight, now: now, calendar: calendar) == "Yesterday")
        // Under a "Yesterday" heading the row shows the time, not the day again.
        #expect(JournalDates.label(for: lateLastNight, now: now, calendar: calendar).contains("11:50"))
    }

    @Test func `this week shows the weekday and older entries show the date`() {
        #expect(JournalDates.label(for: daysAgo(3), now: now, calendar: calendar) == "Sunday")
        #expect(JournalDates.label(for: daysAgo(400), now: now, calendar: calendar).contains("2025"))
    }
}
