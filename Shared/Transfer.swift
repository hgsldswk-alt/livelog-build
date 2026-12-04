
import Foundation
import CryptoKit

enum WorkKind: String, Codable, CaseIterable {
    case ticket, template, layout, palette, sticker, category, diagram

    var feature: Premium { Premium(rawValue: rawValue)! }
}

struct PublicShow: Codable, Equatable {
    var title: String
    var artists: [String]
    var category: String
    var date: LocalDay
    var zone: String
    var time: String
    var venue: String
    var link: String?
    var songs: [Song]?

    init(_ show: Show, link: Bool = false, songs: Bool = false) {
        title = show.title
        artists = show.artists
        category = show.category
        date = show.day
        zone = show.zone
        time = show.time
        venue = show.isStream ? "" : show.venue
        self.link = link ? Self.sharingURL(show.link) : nil
        self.songs = songs ? show.songs : nil
    }

    static func sharingURL(_ raw: String) -> String? {
        guard var url = URLComponents(string: raw), let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme), url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        let privatePaths = ["checkout", "receipt", "account", "order", "wallet", "barcode", "qrcode", "payment"]
        let segments = url.path.lowercased().split(separator: "/")
        guard !segments.contains(where: { part in privatePaths.contains { part.hasPrefix($0) } }) else { return nil }
        url.query = nil
        url.fragment = nil
        return url.url?.absoluteString
    }

    func draft() throws -> Show {
        var show = Show(title: title, day: date, time: time, zone: zone, artists: artists,
                        venue: venue, category: category, link: link.flatMap(Self.sharingURL) ?? "", songs: songs ?? [])
        try show.normalize()
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LogError.invalid }
        return show
    }
}

struct Work: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: WorkKind
    var name = ""
    var color = "2B4C9B"
    var layout = 0
    var scope = "annual"
    var modules = ["venues", "topVenue", "distance", "expenses"]
    var pattern = "none"
    var sticker = "star"
    var artwork: Data?
    var reference: UUID?
    var template: PublicShow?
    var tour = ""
    var defaultExpenses: [String] = []

    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 120, color.count == 6, UInt32(color, radix: 16) != nil,
              (0..<6).contains(layout), ["annual", "single", "milestone"].contains(scope),
              Set(modules).count == modules.count,
              modules.allSatisfy({ ["venues", "topVenue", "distance", "expenses"].contains($0) }),
              (artwork?.count ?? 0) <= 3_000_000,
              defaultExpenses.allSatisfy({ !$0.isEmpty }) else { throw LogError.invalid }
        if kind == .template {
            guard let template else { throw LogError.invalid }
            _ = try template.draft()
        }
    }

    func apply(to show: inout Show) throws {
        switch kind {
        case .ticket:
            show.ticket = id
            show.color = color
        case .palette:
            show.color = color
        case .category:
            show.category = name
        case .template:
            guard let template else { throw LogError.invalid }
            let draft = try template.draft()
            show.title = draft.title
            show.artists = draft.artists
            show.venue = draft.venue
            show.zone = draft.zone
            show.time = draft.time
            show.category = draft.category
            show.tour = tour
            show.songs = draft.songs
            if show.expenses.isEmpty { show.expenses = defaultExpenses.map { Expense(category: $0) } }
        case .layout, .sticker, .diagram:
            break
        }
    }
}

enum Imported {
    case show(PublicShow)
    case work(Work)

    var title: String {
        switch self {
        case .show(let show): show.title
        case .work(let work): work.name
        }
    }
}

enum Transfer {
    static let qrLimit = 1000
    static let limit = 5_000_000

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func encode(_ imported: Imported) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let type: String
        let data: Data
        switch imported {
        case .show(let show):
            _ = try show.draft()
            type = "show"
            data = try encoder.encode(show)
        case .work(var work):
            try work.validate()
            work.reference = nil
            type = work.kind.rawValue
            data = try encoder.encode(work)
        }
        guard data.count <= limit else { throw LogError.length }
        return "LL|1|\(type)|\(data.count)|\(digest(data))|\(data.base64EncodedString())|END"
    }

    static func decode(_ source: String) throws -> Imported {
        guard source.utf8.count <= limit * 2 else { throw LogError.length }
        let raw = source.filter { !$0.isWhitespace }
        guard raw.hasPrefix("LL|") else { throw LogError.header }
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count > 1, parts[1] == "1" else { throw LogError.version }
        guard parts.count > 2 else { throw LogError.type }
        let kind = WorkKind(rawValue: String(parts[2]))
        guard parts[2] == "show" || kind != nil else { throw LogError.type }
        guard parts.count > 3, let length = Int(parts[3]), (1...limit).contains(length) else {
            throw LogError.length
        }
        guard parts.count > 4, parts[4].count == 16 else { throw LogError.checksum }
        guard parts.count > 5, let data = Data(base64Encoded: String(parts[5])), length == data.count else {
            throw LogError.length
        }
        guard parts.count == 7, parts[6] == "END" else { throw LogError.ending }
        guard digest(data) == parts[4] else { throw LogError.checksum }
        let decoder = JSONDecoder()
        if let kind {
            var work = try decoder.decode(Work.self, from: data)
            guard kind == work.kind else { throw LogError.type }
            work.reference = nil
            try work.validate()
            return .work(work)
        }
        let show = try decoder.decode(PublicShow.self, from: data)
        _ = try show.draft()
        return .show(show)
    }

    static func parts(_ code: String) throws -> [String] {
        if code.utf8.count <= qrLimit { return [code] }
        let bytes = Array(code.utf8)
        let chunk = 880
        let count = (bytes.count + chunk - 1) / chunk
        guard count <= 30 else { throw LogError.length }
        let group = digest(Data(bytes))
        return (0..<count).map { i in
            let text = String(decoding: bytes[i * chunk..<min(bytes.count, (i + 1) * chunk)], as: UTF8.self)
            return "LLP|\(group)|\(i + 1)|\(count)|\(text)"
        }
    }
}

struct QRCollector {
    private var group: String?
    private var count = 0
    private var pieces: [Int: String] = [:]
    var progress: String { "\(pieces.count)/\(count)" }

    mutating func accept(_ text: String) throws -> Imported? {
        guard text.hasPrefix("LLP|") else { return try Transfer.decode(text) }
        let p = text.split(separator: "|", maxSplits: 4)
        guard p.count == 5, p[1].count == 16, text.utf8.count <= Transfer.qrLimit,
              let index = Int(p[2]), let total = Int(p[3]), (2...30).contains(total),
              (1...total).contains(index) else { throw LogError.length }
        if let group, group != p[1] || total != count { throw LogError.invalid }
        if let previous = pieces[index], previous != p[4] { throw LogError.checksum }
        group = String(p[1])
        count = total
        pieces[index] = String(p[4])
        guard pieces.count == count else { return nil }
        let code = (1...count).compactMap { pieces[$0] }.joined()
        guard Transfer.digest(Data(code.utf8)) == group else { throw LogError.checksum }
        let imported = try Transfer.decode(code)
        self = QRCollector()
        return imported
    }
}

struct ShareFields {
    var expenses = false
    var ticketPrice = false
    var seat = false
    var companions = false
}

struct CardFacts {
    let title: String
    let subtitle: String
    let fee: [String: Decimal]?
    let price: [String: Decimal]?
    let seat: String?
    let companions: String?

    init(_ show: Show, fields: ShareFields) {
        title = show.title
        subtitle = [show.day.text, show.venue].filter { !$0.isEmpty }.joined(separator: " · ")
        fee = fields.expenses ? Archive.money(show.expenses) : nil
        price = fields.ticketPrice ? Archive.money(show.expenses.filter { $0.category == "ticket" }) : nil
        seat = fields.seat && !show.seat.isEmpty ? show.seat : nil
        companions = fields.companions && !show.companions.isEmpty ? show.companions : nil
    }
}

enum CSV {
    static let headers = ["date", "title", "time", "zone", "artists", "venue", "city", "category", "status", "expenses"]

    static func rows(_ source: String) throws -> [[String]] {
        let text = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var all: [[String]] = []
        var row: [String] = []
        var cell = ""
        var quoted = false
        var closed = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let char = chars[i]
            if quoted {
                if char == "\"" && i + 1 < chars.count && chars[i + 1] == "\"" {
                    cell.append(char)
                    i += 1
                } else if char == "\"" {
                    quoted = false
                    closed = true
                } else { cell.append(char) }
            } else if char == "," || char == "\n" {
                row.append(cell)
                cell = ""
                closed = false
                if char == "\n" {
                    if row.contains(where: { !$0.isEmpty }) { all.append(row) }
                    row = []
                }
            } else {
                guard !closed else { throw LogError.invalid }
                if char == "\"" && cell.isEmpty { quoted = true }
                else { cell.append(char) }
            }
            i += 1
        }
        guard !quoted else { throw LogError.ending }
        row.append(cell)
        if row.contains(where: { !$0.isEmpty }) { all.append(row) }
        return all
    }

    static func show(_ row: [String], mapping: [String: Int], zone: String, order: String) throws -> Show {
        func value(_ key: String) -> String {
            guard let i = mapping[key], row.indices.contains(i) else { return "" }
            return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let input = value("date")
        let date: LocalDay
        if let iso = try? LocalDay(input) { date = iso }
        else {
            let values = input.split(whereSeparator: { "/.-".contains($0) }).compactMap { Int($0) }
            guard values.count == 3 else { throw LogError.date }
            switch order {
            case "mdy": date = try LocalDay(year: values[2], month: values[0], day: values[1])
            case "dmy": date = try LocalDay(year: values[2], month: values[1], day: values[0])
            default: date = try LocalDay(year: values[0], month: values[1], day: values[2])
            }
        }
        let title = value("title")
        guard !title.isEmpty else { throw LogError.invalid }
        var show = Show(title: title, day: date, time: value("time"),
                        zone: value("zone").isEmpty ? zone : value("zone"),
                        artists: value("artists").split(separator: "|").map(String.init),
                        venue: value("venue"), city: value("city"),
                        category: value("category").isEmpty ? "other" : value("category"),
                        status: ShowStatus(rawValue: value("status")) ?? .attended)
        let expenses = value("expenses")
        if !expenses.isEmpty {
            guard let data = expenses.data(using: .utf8) else { throw LogError.invalid }
            show.expenses = try JSONDecoder().decode([Expense].self, from: data)
        }
        try show.normalize()
        return show
    }

    static func encode(_ shows: [Show]) throws -> Data {
        func row(_ cells: [String]) -> String {
            cells.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",")
        }
        let lines = try shows.map { show in
            let expenses = String(decoding: try JSONEncoder().encode(show.expenses), as: UTF8.self)
            return row([show.day.text, show.title, show.time, show.zone, show.artists.joined(separator: "|"),
                        show.venue, show.city, show.category, show.status.rawValue, expenses])
        }
        return Data(([row(headers)] + lines).joined(separator: "\n").utf8)
    }
}
