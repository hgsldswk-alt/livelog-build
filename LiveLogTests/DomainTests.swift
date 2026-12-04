
import XCTest
@testable import LiveLog

final class DomainTests: XCTestCase {
    func testCivilDateAcrossZonesAndYearBoundary() throws {
        let day = try LocalDay("2026-01-01")
        let moment = try day.instant(time: "00:15", zone: "Asia/Tokyo")
        XCTAssertEqual(LocalDay.today(in: "America/Los_Angeles", now: moment).text, "2025-12-31")
        XCTAssertEqual(LocalDay.today(in: "Asia/Tokyo", now: moment), day)
        let show = Show(day: day, time: "00:15", zone: "Asia/Tokyo")
        let copy = try JSONDecoder().decode(Show.self, from: JSONEncoder().encode(show))
        XCTAssertEqual(copy.day.year, 2026)
        XCTAssertEqual(copy.day, day)
        XCTAssertEqual(copy.zone, show.zone)
        XCTAssertEqual(try LocalDay("2000-02-29").text, "2000-02-29")
        XCTAssertEqual(try LocalDay("1950-01").day, 0)
        XCTAssertEqual(try LocalDay("2100-12-31").day, 31)
        for invalid in ["4044-12-03", "1949-01-01", "2101-01-01", "2100-02-29", "2026-04-31", "2026-04-00", "2026-01-01-"] {
            XCTAssertThrowsError(try LocalDay(invalid), invalid)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(LocalDay.self, from: Data("\"4044-12-03\"".utf8)))
        XCTAssertThrowsError(try LocalDay("2026-03-08").instant(time: "02:30", zone: "America/Los_Angeles"))
    }

    func testLotteryTransitionsMergeAndRollback() throws {
        var archive = Archive()
        let show = Show(title: "One tour", day: try LocalDay("2027-01-02"), time: "19:00", zone: "Asia/Tokyo", venue: "Hall")
        let one = Entry(show: show)
        let two = Entry(show: show, status: .waiting, batch: "Second")
        archive.entries = [one, two]
        XCTAssertThrowsError(try archive.advance(one.id, to: .won))
        try archive.advance(one.id, to: .applied)
        try archive.advance(one.id, to: .waiting)
        try archive.advance(one.id, to: .won, build: true)
        try archive.advance(two.id, to: .won, build: true)
        try archive.linkPlan(two.id)
        XCTAssertEqual(archive.shows.count, 1)
        XCTAssertEqual(archive.entries[0].plannedID, archive.entries[1].plannedID)
        try archive.advance(one.id, to: .paid)
        XCTAssertNotNil(archive.entries[0].paidAt)
        XCTAssertThrowsError(try archive.advance(one.id, to: .lost))
        try archive.advance(two.id, to: .lost)
        XCTAssertEqual(archive.shows.count, 1)
        try archive.advance(one.id, to: .won)
        try archive.advance(one.id, to: .lost)
        XCTAssertTrue(archive.shows.isEmpty)

        var matinee = show
        matinee.time = "13:30"
        archive.entries = [Entry(show: show, status: .won), Entry(show: matinee, status: .won)]
        for id in archive.entries.map(\.id) { try archive.linkPlan(id) }
        XCTAssertEqual(archive.shows.count, 2)
    }

    func testInvalidPaidTransitionLeavesEntryUnchanged() throws {
        var archive = Archive()
        let entry = Entry(status: .won)
        archive.entries = [entry]
        XCTAssertThrowsError(try archive.advance(entry.id, to: .paid))
        XCTAssertEqual(archive.entries, [entry])
    }

    func testPaymentReminderHoursAndPaidCancellation() throws {
        let due = try LocalDay("2026-12-03").instant(time: "23:59", zone: "Asia/Tokyo")
        var entry = Entry(status: .won, deadline: due)
        let dayBefore = due.addingTimeInterval(-25 * 3600)
        XCTAssertEqual(entry.paymentTimes(now: dayBefore), [due.addingTimeInterval(-24 * 3600), due.addingTimeInterval(-2 * 3600)])
        XCTAssertEqual(entry.paymentTimes(now: due.addingTimeInterval(-3 * 3600)), [due.addingTimeInterval(-2 * 3600)])
        XCTAssertTrue(entry.paymentTimes(now: due).isEmpty)
        entry.status = .paid
        XCTAssertTrue(entry.paymentTimes(now: dayBefore).isEmpty)
        entry.status = .won
        entry.reminders = false
        XCTAssertTrue(entry.paymentTimes(now: dayBefore).isEmpty)
    }

    func testMoneyKeepsCurrenciesRefundZeroAndUnknownSeparate() {
        let rows = [Expense(amount: 10000), Expense(amount: -2000, people: 2),
                    Expense(currency: "USD", amount: 0), Expense(currency: "CNY", amount: nil)]
        XCTAssertEqual(Archive.money(rows), ["JPY": 9000, "USD": 0])
        let travel = Trip(name: "One trip", distance: 200, expenses: [Expense(category: "transport", amount: 400)])
        var archive = Archive()
        archive.trips = [travel]
        let shows = [Show(artists: ["A", "B"], expenses: rows, trip: travel.id), Show(trip: travel.id)]
        XCTAssertEqual(archive.travel(shows).count, 1)
        XCTAssertEqual(archive.totals(shows)["JPY"], 9400)
    }

    func testCopyNextDayAndStreamNormalization() throws {
        var original = Show(title: "Two days", day: try LocalDay("2026-12-31"), time: "19:00", zone: "Asia/Tokyo",
                            tour: "Tour", artists: ["One", "Two"], venue: "Hall", status: .attended,
                            companions: "Friend", seatArea: "B", pin: SeatPin(x: 0.3, y: 0.5),
                            media: [Media()], songs: [Song(title: "Song")], expenses: [Expense(amount: 5)])
        let next = try original.nextDay()
        XCTAssertEqual(next.day.text, "2027-01-01")
        XCTAssertNotEqual(next.id, original.id)
        XCTAssertEqual(next.status, .draft)
        XCTAssertEqual(next.venue, original.venue)
        XCTAssertEqual(next.artists, original.artists)
        XCTAssertEqual(next.songs, original.songs)
        XCTAssertTrue(try original.nextDay(copySongs: false).songs.isEmpty)
        XCTAssertTrue(next.seat.isEmpty && next.media.isEmpty && next.expenses.isEmpty && next.companions.isEmpty)
        XCTAssertNil(next.pin)
        original.category = "stream"
        try original.normalize()
        XCTAssertTrue(original.venue.isEmpty && original.seat.isEmpty)
        XCTAssertNil(original.pin)
    }

    func testCodeValidationAndFragments() throws {
        let item = Work(kind: .palette, name: "Example")
        let code = try Transfer.encode(.work(item))
        XCTAssertTrue(code.utf8.allSatisfy { $0 < 128 })
        guard case .work(let decoded) = try Transfer.decode(code) else { return XCTFail("Expected work") }
        XCTAssertEqual(decoded, item)
        assertError(.header, "INVALID")
        assertError(.version, code.replacingOccurrences(of: "LL|1|", with: "LL|2|"))
        assertError(.type, code.replacingOccurrences(of: "|palette|", with: "|unknown|"))
        assertError(.ending, String(code.dropLast(3)))
        let pieces = code.components(separatedBy: "|")
        var altered = pieces
        altered[4] = String(repeating: "0", count: 16)
        assertError(.checksum, altered.joined(separator: "|"))
        altered = pieces
        altered[5] = String(altered[5].dropLast(4))
        assertError(.length, altered.joined(separator: "|"))
        let large = Work(kind: .sticker, name: "Large", artwork: Data(repeating: 42, count: 2200))
        let fragments = try Transfer.parts(Transfer.encode(.work(large)))
        XCTAssertGreaterThan(fragments.count, 1)
        var collector = QRCollector()
        for part in fragments.dropFirst().reversed() {
            XCTAssertNil(try collector.accept(part))
            XCTAssertLessThanOrEqual(part.utf8.count, Transfer.qrLimit)
        }
        guard case .work(let copy)? = try collector.accept(fragments[0]) else { return XCTFail("Expected assembled code") }
        XCTAssertEqual(copy, large)
    }

    private func assertError(_ expected: LogError, _ code: String) {
        XCTAssertThrowsError(try Transfer.decode(code)) { XCTAssertEqual($0 as? LogError, expected) }
    }

    func testPublicWhitelistAndCardPrivacy() throws {
        let show = Show(title: "Shared event", companions: "SECRET PERSON", seatArea: "SECRET SEAT",
                        seatNumber: "SECRET NUMBER", media: [.init()], expenses: [Expense(amount: 19273)])
        let publicShow = PublicShow(show)
        let data = try JSONEncoder().encode(publicShow)
        let fields = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["title", "artists", "category", "date", "zone", "time", "venue"])
        let draft = try publicShow.draft()
        XCTAssertTrue(draft.expenses.isEmpty && draft.companions.isEmpty && draft.seat.isEmpty && draft.media.isEmpty)
        let facts = CardFacts(show, fields: ShareFields())
        XCTAssertNil(facts.fee)
        XCTAssertNil(facts.price)
        XCTAssertNil(facts.seat)
        XCTAssertNil(facts.companions)
    }

    func testPhotoGateAndSuccessfulAllowanceOnlyOnce() throws {
        var access = Access()
        XCTAssertNil(try access.photoFeature(existing: 0, adding: 1, pro: false))
        XCTAssertThrowsError(try access.photoFeature(existing: 0, adding: 3, pro: false))
        XCTAssertEqual(try access.photoFeature(existing: 1, adding: 1, pro: false), .extraPhoto)
        XCTAssertThrowsError(try access.perform(.extraPhoto, pro: false) { throw LogError.media } as Void)
        XCTAssertFalse(access.used.contains(.extraPhoto))
        XCTAssertEqual(try access.perform(.extraPhoto, pro: false) { 2 }, 2)
        XCTAssertThrowsError(try access.photoFeature(existing: 1, adding: 1, pro: false))
        XCTAssertThrowsError(try access.perform(.extraPhoto, pro: false) { 3 })
        XCTAssertNil(try access.photoFeature(existing: 10, adding: 10, pro: true))
        XCTAssertTrue(access.allows(.pin, pro: false))
    }

    func testMilestonesOnlyOnceAndCountAttendance() {
        var archive = Archive()
        archive.shows = (1...100).map { i in Show(title: "Show \(i)", venue: "Hall", status: .attended) }
        archive.shows.append(Show(venue: "Hall", status: .planned))
        archive.updateMilestones()
        let initial = archive.milestones
        XCTAssertEqual(Set(initial.map(\.id)), ["total-10", "total-50", "total-100", "venue-Hall"])
        archive.shows.removeFirst()
        archive.updateMilestones()
        archive.shows.append(Show(venue: "Hall", status: .attended))
        archive.updateMilestones()
        XCTAssertEqual(archive.milestones, initial)
    }

    func testCSVQuotingRoundTripAndMalformedDates() throws {
        let show = Show(title: "One, \"Two\"", day: try LocalDay("2024-02-29"), expenses: [Expense(amount: 0)])
        let text = String(decoding: try CSV.encode([show]), as: UTF8.self)
        let rows = try CSV.rows(text)
        XCTAssertEqual(rows.count, 2)
        let mapping = Dictionary(uniqueKeysWithValues: rows[0].enumerated().map { ($0.element, $0.offset) })
        let rebuilt = try CSV.show(rows[1], mapping: mapping, zone: "Asia/Tokyo", order: "ymd")
        XCTAssertEqual(rebuilt.title, show.title)
        XCTAssertEqual(rebuilt.expenses, show.expenses)
        XCTAssertThrowsError(try CSV.show(["02/29/4044", "Invalid"], mapping: ["date": 0, "title": 1], zone: "Asia/Tokyo", order: "mdy"))
    }
}
