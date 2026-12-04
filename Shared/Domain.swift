
import Foundation

enum LogError: String, Error {
    case date, transition, duplicate, invalid, media, locked, version, type, length, checksum, ending, header
}

struct LocalDay: Codable, Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    init(year: Int, month: Int, day: Int) throws {
        guard (1950...2100).contains(year), (1...12).contains(month), (0...31).contains(day) else {
            throw LogError.date
        }
        let pieces = DateComponents(year: year, month: month, day: max(1, day))
        guard let date = Self.calendar.date(from: pieces) else { throw LogError.date }
        let actual = Self.calendar.dateComponents([.year, .month, .day], from: date)
        guard actual.year == year, actual.month == month, actual.day == max(1, day) else { throw LogError.date }
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ text: String) throws {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts[0].count == 4,
              parts[1].count == 2, (parts.count == 2 || parts[2].count == 2),
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]) else { throw LogError.date }
        let day = parts.count == 3 ? Int(parts[2]) ?? 0 : 0
        guard parts.count == 2 || day > 0 else { throw LogError.date }
        try self.init(year: year, month: month, day: day)
    }

    init(from decoder: Decoder) throws { try self.init(decoder.singleValueContainer().decode(String.self)) }
    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(text)
    }

    var text: String {
        let prefix = String(format: "%04d-%02d", year, month)
        return day == 0 ? prefix : prefix + String(format: "-%02d", day)
    }
    var date: Date { Self.calendar.date(from: DateComponents(year: year, month: month, day: max(1, day)))! }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.text < rhs.text }

    static func today(in zone: String, now: Date = .now) -> Self {
        var calendar = Self.calendar
        calendar.timeZone = TimeZone(identifier: zone) ?? calendar.timeZone
        let d = calendar.dateComponents([.year, .month, .day], from: now)
        return (try? Self(year: d.year!, month: d.month!, day: d.day!)) ?? (try! Self("2100-12-31"))
    }

    func advanced(_ days: Int) throws -> Self {
        guard day > 0, let date = Self.calendar.date(byAdding: .day, value: days, to: date) else {
            throw LogError.date
        }
        let pieces = Self.calendar.dateComponents([.year, .month, .day], from: date)
        return try Self(year: pieces.year!, month: pieces.month!, day: pieces.day!)
    }

    func instant(time: String, zone: String) throws -> Date {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard day > 0, parts.count == 2, parts.allSatisfy({
            $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isNumber }
        }), let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute),
              let tz = TimeZone(identifier: zone) else { throw LogError.date }
        var c = Self.calendar
        c.timeZone = tz
        let p = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard let date = c.date(from: p) else { throw LogError.date }
        let actual = c.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard actual.year == year, actual.month == month, actual.day == day,
              actual.hour == hour, actual.minute == minute else { throw LogError.date }
        return date
    }
}

enum ShowStatus: String, Codable, CaseIterable { case draft, planned, attended, missed, canceled }
enum LotteryStatus: String, Codable, CaseIterable {
    case upcoming, applied, waiting, won, lost, paid

    var next: [Self] {
        switch self {
        case .upcoming: [.applied]
        case .applied: [.waiting, .upcoming]
        case .waiting: [.won, .lost, .applied]
        case .won: [.paid, .lost, .waiting]
        case .lost: [.waiting, .won]
        case .paid: [.won]
        }
    }
}

struct Expense: Codable, Identifiable, Equatable {
    static let categories = ["ticket", "goods", "drink", "hotel", "transport", "fee", "other"]
    var id = UUID()
    var category = "ticket"
    var currency = "JPY"
    var amount: Decimal?
    var people = 1

    var share: Decimal? { self.amount.map { $0 / Decimal(max(1, self.people)) } }
    var valid: Bool {
        people > 0 && currency.count == 3 && currency.allSatisfy { $0.isASCII && $0.isUppercase }
            && amount?.isNaN != true
    }
}

struct Media: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case photo, video }
    static let tags = ["view", "ticket", "goods", "outfit", "schedule", "other"]
    var id = UUID()
    var kind: Kind = .photo
    var tag = "view"
    var caption = ""
    var file: String { id.uuidString + (kind == .photo ? ".jpg" : ".mov") }
}

struct SeatPin: Codable, Equatable {
    var x: Double
    var y: Double
    var photo: UUID?
    var map = "arena"
    var diagram: UUID?
    var valid: Bool { (0...1).contains(x) && (0...1).contains(y) }
}

struct Song: Codable, Identifiable, Equatable {
    static let kinds = ["song", "mc", "rehearsal", "opening", "guest", "encore", "encore2", "encore3"]
    var id = UUID()
    var title = ""
    var stage = ""
    var artist = ""
    var kind = "song"
    var first = false
}

struct Trip: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var distance: Double?
    var fromLat: Double?
    var fromLon: Double?
    var toLat: Double?
    var toLon: Double?
    var expenses: [Expense] = []
    var estimated: Double? {
        guard let fromLat, let fromLon, let toLat, let toLon,
              abs(fromLat) <= 90, abs(toLat) <= 90, abs(fromLon) <= 180, abs(toLon) <= 180 else { return nil }
        let radians = Double.pi / 180
        let a = pow(sin((toLat - fromLat) * radians / 2), 2)
            + cos(fromLat * radians) * cos(toLat * radians) * pow(sin((toLon - fromLon) * radians / 2), 2)
        return 4 * 6371 * asin(sqrt(min(1, max(0, a))))
    }
    var kilometers: Double? { distance ?? estimated }
}

struct Show: Codable, Identifiable, Equatable {
    static let categories = [
        "solo", "joint", "festival", "play", "musical", "fan", "cheki", "release",
        "handshake", "talk", "sign", "screening", "sports", "stream", "recording", "other"
    ]
    var id = UUID()
    var title = ""
    var day = LocalDay.today(in: TimeZone.current.identifier)
    var time = ""
    var zone = TimeZone.current.identifier
    var tour = ""
    var artists: [String] = []
    var venue = ""
    var city = ""
    var category = "solo"
    var status: ShowStatus = .draft
    var rating = 0
    var favorite = false
    var notes = ""
    var companions = ""
    var link = ""
    var tags: [String] = []
    var seatArea = ""
    var seatFloor = ""
    var seatRow = ""
    var seatNumber = ""
    var seatView = ""
    var pin: SeatPin?
    var media: [Media] = []
    var cover: UUID?
    var songs: [Song] = []
    var expenses: [Expense] = []
    var trip: UUID?
    var weather = ""
    var temperature: Double?
    var ticket: UUID?
    var color = ""
    var generated = false
    var reminder: Date?
    var anniversary = false

    var isStream: Bool { category == "stream" }
    var seat: String { [seatArea, seatFloor, seatRow, seatNumber].filter { !$0.isEmpty }.joined(separator: " · ") }
    var photos: [Media] { media.filter { $0.kind == .photo } }
    var coverPhoto: Media? { photos.first { $0.id == self.cover } ?? photos.first }
    var sameDayToday: LocalDay { LocalDay.today(in: zone) }

    mutating func normalize() throws {
        guard TimeZone(identifier: zone) != nil else { throw LogError.date }
        if status == .planned && day.day == 0 { throw LogError.date }
        if !time.isEmpty { _ = try day.instant(time: time, zone: zone) }
        guard (0...5).contains(rating), pin?.valid != false, temperature?.isFinite != false,
              expenses.allSatisfy(\.valid) else { throw LogError.invalid }
        if isStream {
            venue = ""
            seatArea = ""
            seatFloor = ""
            seatRow = ""
            seatNumber = ""
            seatView = ""
            pin = nil
        }
    }

    func matches(_ other: Self) -> Bool {
        func key(_ value: String) -> String {
            value.split(whereSeparator: \.isWhitespace).joined(separator: " ").folding(
                options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja")
            )
        }
        return day == other.day && time == other.time && zone == other.zone && !key(title).isEmpty
            && key(title) == key(other.title) && key(venue) == key(other.venue) && isStream == other.isStream
    }

    func nextDay(copySongs: Bool = true) throws -> Self {
        var result = Show(title: title, day: try day.advanced(1), time: time, zone: zone, tour: tour,
                          artists: artists, venue: venue, city: city, category: category)
        if copySongs { result.songs = songs }
        result.ticket = ticket
        result.color = color
        return result
    }
}

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var show = Show()
    var status: LotteryStatus = .upcoming
    var application: Date?
    var result: Date?
    var deadline: Date?
    var paidAt: Date?
    var quantity = 1
    var batch = ""
    var notes = ""
    var link = ""
    var price: Decimal?
    var currency = "JPY"
    var plannedID: UUID?
    var reminders = true

    func paymentTimes(now: Date) -> [Date] {
        guard status == .won, reminders, let deadline else { return [] }
        return [24.0, 2.0].map { deadline.addingTimeInterval(-$0 * 3600) }.filter { $0 > now }
    }
}

enum Premium: String, Codable, CaseIterable {
    case extraPhoto, pin, annualStyle, singleStyle, theme, customColor, statistics, csv, pdf
    case ticket, template, layout, palette, sticker, category, diagram
}

struct Access: Codable {
    var used: Set<Premium> = []
    func allows(_ feature: Premium, pro: Bool) -> Bool { pro || !used.contains(feature) }

    mutating func perform<T>(_ feature: Premium, pro: Bool, _ operation: () throws -> T) throws -> T {
        guard allows(feature, pro: pro) else { throw LogError.locked }
        let value = try operation()
        if !pro { used.insert(feature) }
        return value
    }

    func photoFeature(existing: Int, adding: Int, pro: Bool) throws -> Premium? {
        if pro || adding == 0 || adding <= max(0, 1 - existing) { return nil }
        guard existing <= 1, adding <= 2 - existing, allows(.extraPhoto, pro: false) else { throw LogError.locked }
        return .extraPhoto
    }
}

struct Milestone: Codable, Identifiable, Equatable {
    var id: String
    var count: Int
    var venue: String?
}

struct Archive: Codable {
    var schema = 1
    var shows: [Show] = []
    var entries: [Entry] = []
    var trips: [Trip] = []
    var library: [Work] = []
    var milestones: [Milestone] = []
    var access = Access()
    var savedShows = 0
    var notifications = true
    var dark = false
    var wished: [String] = []
    var aliases: [String: String] = [:]
    var expenseCategories: [String] = []
    var premiumArtifacts: Set<String>?

    static func money(_ expenses: [Expense]) -> [String: Decimal] {
        expenses.reduce(into: [:]) { totals, expense in
            if let share = expense.share { totals[expense.currency, default: 0] += share }
        }
    }

    func travel(_ shows: [Show]) -> [Trip] {
        let ids = Set(shows.compactMap(\.trip))
        return trips.filter { ids.contains($0.id) }
    }

    func totals(_ shows: [Show]) -> [String: Decimal] {
        Self.money(shows.flatMap(\.expenses) + travel(shows).flatMap(\.expenses))
    }

    mutating func advance(_ id: UUID, to next: LotteryStatus, now: Date = .now, build: Bool = false) throws {
        var result = self
        try result.applyTransition(id, to: next, now: now, build: build)
        self = result
    }

    private mutating func applyTransition(_ id: UUID, to next: LotteryStatus, now: Date, build: Bool) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { throw LogError.invalid }
        let old = entries[index].status
        guard old == next || old.next.contains(next) else { throw LogError.transition }
        entries[index].status = next
        if next == .paid && old != .paid { entries[index].paidAt = now }
        if next != .paid { entries[index].paidAt = nil }
        if next == .won || next == .paid {
            if build || next == .paid { try linkPlan(id) }
        } else if let plan = entries[index].plannedID {
            entries[index].plannedID = nil
            retainOrRemovePlan(plan)
        }
    }

    mutating func retainOrRemovePlan(_ id: UUID) {
        guard !entries.contains(where: { $0.plannedID == id }),
              let index = shows.firstIndex(where: { $0.id == id && $0.generated && $0.status == .planned }) else { return }
        shows.remove(at: index)
    }

    mutating func linkPlan(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              [.won, .paid].contains(entries[index].status) else { throw LogError.transition }
        var candidate = entries[index].show
        try candidate.normalize()
        guard !candidate.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              candidate.day.day > 0 else { throw LogError.invalid }
        if let old = entries[index].plannedID, shows.contains(where: { $0.id == old }) { return }
        if let match = shows.first(where: { $0.matches(candidate) && $0.status != .canceled }) {
            entries[index].plannedID = match.id
            if match.status == .draft, let existing = shows.firstIndex(where: { $0.id == match.id }) {
                shows[existing].status = .planned
            }
        } else {
            candidate.id = UUID()
            candidate.status = .planned
            candidate.generated = true
            shows.append(candidate)
            entries[index].plannedID = candidate.id
        }
    }

    mutating func updateMilestones() {
        let done = shows.filter { $0.status == .attended }
        var marks = [10, 50, 100].filter { done.count >= $0 }.map {
            Milestone(id: "total-\($0)", count: $0, venue: nil)
        }
        let groups = Dictionary(grouping: done.filter { !$0.venue.isEmpty && !$0.isStream }, by: \.venue)
        for (venue, shows) in groups.sorted(by: { $0.key < $1.key }) where shows.count >= 10 {
            marks.append(Milestone(id: "venue-\(venue)", count: 10, venue: venue))
        }
        let existing = Set(milestones.map(\.id))
        milestones.append(contentsOf: marks.filter { !existing.contains($0.id) })
    }
}
