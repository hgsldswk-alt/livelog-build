
import Foundation
#if DEBUG
import UIKit
#endif

@MainActor
enum Seed {
    static func populate(_ store: LogStore) throws {
        let state = Launch.state
        guard state != "empty" else { return }
        let zone = "Asia/Tokyo"
        let today = LocalDay.today(in: zone)
        let base = try today.advanced(-11)
        var imageFiles: [String: Data] = [:]
        let seat = Media(tag: "view")
        let ticket = Media(tag: "ticket")
        let goods = Media(tag: "goods")
        for (name, item) in [("demo-seat", seat), ("demo-ticket", ticket), ("demo-goods", goods)] {
            if let file = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "SeedMedia")
                ?? Bundle.main.url(forResource: name, withExtension: "jpg") {
                imageFiles[item.file] = try Data(contentsOf: file)
            }
        }
        let photos = [seat, ticket, goods].filter { imageFiles[$0.file] != nil }
        var history = Show(title: L("seed.history"), day: base, time: "18:30", zone: zone,
                           artists: [L("seed.artist")], venue: L("seed.venue"), city: L("seed.city"),
                           category: state == "unknown" ? L("seed.category") : "solo", status: .attended,
                           companions: L("seed.friend"), seatArea: "B", seatRow: "8", seatNumber: "12",
                           pin: SeatPin(x: 0.57, y: 0.65), media: photos, cover: photos.first?.id,
                           songs: [Song(title: L("seed.song1")), Song(title: L("seed.song2")),
                                   Song(title: L("seed.song3"), kind: "encore")],
                           expenses: [Expense(amount: 13200)])
        if base.year < today.year { history.day = today }
        let next = Show(title: L("seed.next"), day: try today.advanced(9), time: "18:30", zone: zone,
                        artists: [L("seed.artist")], venue: L("seed.venue"), status: .planned)
        let extra = Show(title: L("seed.extra"), day: try today.advanced(10), time: "19:00", zone: zone,
                         venue: L("seed.arena"))
        let due = state == "overdue" ? Date.now.addingTimeInterval(-5400)
            : max(try today.instant(time: "23:59", zone: zone), Date.now.addingTimeInterval(3600))
        let won = Entry(show: extra, status: .won, deadline: due, price: 8800)
        let waiting = Entry(show: Show(title: L("seed.festival"), day: try today.advanced(18), zone: zone),
                            status: .waiting, result: Date.now.addingTimeInterval(432000))
        let paid = Entry(show: history, status: .paid, paidAt: Date.now.addingTimeInterval(-86400 * 29), plannedID: history.id)
        let lost = Entry(show: Show(title: L("seed.lost"), day: try today.advanced(-16), zone: zone), status: .lost,
                         result: Date.now.addingTimeInterval(-86400 * 35))
        var archive = Archive()
        switch state {
        #if DEBUG
        case "store-evidence", "review-demo":
            archive = try evidence(history: history, today: LocalDay.today(in: TimeZone.current.identifier),
                                   includeSecondShow: state == "store-evidence")
        #endif
        case "planned":
            archive.shows = [next]
            imageFiles = [:]
        case "lost":
            archive.entries = [lost]
            imageFiles = [:]
        case "no-next", "denied", "unknown", "year":
            archive.shows = [history]
        default:
            archive.shows = [history, next]
            for offset in 1...11 {
                var prior = Show(title: L("seed.history") + " \(offset + 1)", day: try today.advanced(-12 - offset),
                                 zone: zone, venue: offset < 4 ? L("seed.venue") : L("seed.arena"), status: .attended)
                if prior.day.year < today.year { prior.day = today }
                archive.shows.append(prior)
            }
            let trip = Trip(name: L("seed.city"), distance: 1240)
            archive.trips = [trip]
            archive.shows[0].trip = trip.id
            archive.entries = [won, waiting, paid, lost]
            try archive.linkPlan(won.id)
            archive.updateMilestones()
        }
        try store.commit(archive, attachments: imageFiles)
    }

    #if DEBUG
    private static func evidence(history original: Show, today: LocalDay, includeSecondShow: Bool) throws -> Archive {
        let trip = Trip(name: "Tokyo ↔ Osaka", distance: 1104, expenses: [
            Expense(category: "transport", amount: 29440), Expense(category: "hotel", amount: 8800)
        ])
        var history = original
        history.title = L("seed.evening")
        let january = try LocalDay(year: today.year, month: 1, day: 1)
        history.day = max(january, try today.advanced(-2))
        if includeSecondShow { history.day = max(try january.advanced(1), history.day) }
        history.trip = trip.id
        history.expenses = []
        history.pin = nil
        history.city = "Osaka"
        history.songs = Array(history.songs.prefix(2))
        var archive = Archive()
        archive.trips = [trip]
        archive.shows = [history]
        if includeSecondShow {
            archive.shows.append(Show(title: L("seed.matinee"), day: try history.day.advanced(-1), time: "14:00", zone: history.zone,
                                      artists: history.artists, venue: history.venue, city: history.city,
                                      status: .attended, trip: trip.id))
        }
        archive.library = [Work(kind: .diagram, name: L("seed.venue") + " · A/B/C", artwork: seatingPlan())]
        return archive
    }

    static func friendCode(in archive: Archive) throws -> String? {
        guard let state = Launch.state, ["store-evidence", "review-demo"].contains(state),
              var show = archive.shows.first else { return nil }
        show.songs.append(Song(title: L("seed.song3"), kind: "encore"))
        return try Transfer.encode(.show(PublicShow(show, songs: true)))
    }

    private static func seatingPlan() -> Data? {
        let size = CGSize(width: 620, height: 380)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            func block(_ rect: CGRect, color: UIColor, label: String, ink: UIColor) {
                color.setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: 12).fill()
                guard !label.isEmpty else { return }
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 25, weight: .semibold), .foregroundColor: ink
                ]
                let text = label as NSString
                let size = text.size(withAttributes: attrs)
                text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
            }
            UIColor(red: 0.95, green: 0.97, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            block(CGRect(x: 152, y: 24, width: 316, height: 52), color: .darkGray, label: "STAGE", ink: .white)
            let sections = [("A", 42.0, UIColor.systemTeal), ("B", 224.0, UIColor.systemBlue), ("C", 406.0, UIColor.systemIndigo)]
            for (section, left, color) in sections {
                block(CGRect(x: left, y: 106, width: 172, height: 31), color: color, label: section, ink: .white)
                for row in 0..<10 {
                    for seat in 0..<12 {
                        block(CGRect(x: left + 4 + Double(seat) * 14, y: 153 + Double(row) * 17, width: 10, height: 10),
                              color: color.withAlphaComponent(0.43), label: "", ink: .clear)
                    }
                }
            }
            block(CGRect(x: 225, y: 334, width: 170, height: 34), color: .lightGray, label: "ENTRY", ink: .black)
        }
    }
    #endif
}
