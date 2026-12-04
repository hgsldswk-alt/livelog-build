
import SwiftUI
import UIKit

enum CardShare {
    static let hashtags = "#参戦記録 #参戦まとめ"
    static var storeURL: URL? {
        guard let id = Bundle.main.infoDictionary?["APP_STORE_ID"] as? String, !id.isEmpty,
              id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)")
    }

    @MainActor
    static func png<V: View>(_ view: V) throws -> Data {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { throw LogError.media }
        return data
    }

    static func file(_ data: Data, _ name: String, ext: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = String(name.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }.prefix(64))
        let url = folder.appendingPathComponent(safe.isEmpty ? "LiveLog" : safe).appendingPathExtension(ext)
        try data.write(to: url, options: .atomic)
        return url
    }

    static var message: String { [hashtags, storeURL?.absoluteString ?? ""].filter { !$0.isEmpty }.joined(separator: "\n") }
}

struct PosterLine: Identifiable {
    let id: String
    let title: String
    let value: String
}

struct Poster: View {
    let title: String
    let eyebrow: String
    var count: Int?
    var lines: [PosterLine] = []
    var style = 0
    var vertical = false
    var color = "2B4C9B"
    var pattern = "none"
    var sticker: UIImage?
    var symbol: String?
    var commemorative = false
    var expanded = false
    var exportHeight: CGFloat?

    private var accent: Color { Color(hex: color) }
    private var dark: Bool { [0, 2, 5].contains(style) }
    private var ink: Color { dark ? .white : Theme.night }
    private var background: Color {
        switch style {
        case 1: Theme.yellow
        case 2: Theme.blue
        case 3: .white
        case 4: Color(rgb: 0xEAF0FD)
        default: Theme.night
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 15 : 9) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(eyebrow).font(.caption.bold())
                    Text(title).font(.title3.bold()).lineLimit(expanded ? 2 : nil).minimumScaleFactor(0.72)
                }
                Spacer(minLength: 4)
                if let sticker {
                    Image(uiImage: sticker).resizable().scaledToFit().frame(width: 54, height: 54)
                } else if let symbol {
                    Image(systemName: symbol).font(.title).accessibilityHidden(true)
                } else { Illustration(id: 2).frame(width: 66, height: 66) }
            }
            if let count {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(count)").font(.system(size: 54, weight: .heavy, design: .rounded)).monospacedDigit()
                    Text(L("times.attended")).font(.subheadline.bold())
                }.foregroundStyle(dark ? Theme.yellow : Theme.night)
            }
            if !lines.isEmpty { perforation }
            let columns = style == 2 || style == 4 ? 1 : 2
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(lines) { line in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line.title).font(.caption2)
                        Text(line.value).font(.subheadline.bold()).lineLimit(expanded ? 2 : nil).minimumScaleFactor(0.72)
                    }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
                        .background(dark ? .white.opacity(0.10) : Theme.blue.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 7))
                }
            }
            if pattern != "none" {
                Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: pattern == "dots" ? [1, 4] : [6, 4]))
                    .frame(height: 1).opacity(0.45).accessibilityHidden(true)
            }
            if expanded { Spacer(minLength: 0) }
            perforation
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("app")).font(.caption.bold())
                    Text(commemorative ? L("ticket.keepsake") : "Live Log").font(.caption2)
                    if expanded { Text(CardShare.hashtags).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }
                }
                Spacer()
                if let url = CardShare.storeURL, let image = MediaTools.qr(url.absoluteString) {
                    VStack(spacing: 2) {
                        Image(uiImage: image).interpolation(.none).resizable().frame(width: 41, height: 41)
                            .padding(3).background(.white)
                        Text(L("install.app")).font(.system(size: 8, weight: .bold))
                    }
                }
            }
        }
        .padding(14)
        .frame(height: expanded ? (exportHeight ?? (vertical ? 466 : 350)) : nil, alignment: .topLeading)
        .foregroundStyle(ink)
        .background {
            RoundedRectangle(cornerRadius: 18).fill(background)
            if style == 0 {
                RoundedRectangle(cornerRadius: 18).fill(
                    LinearGradient(stops: [.init(color: Color(rgb: 0x1E3264), location: 0),
                                           .init(color: Theme.night, location: 0.72)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            }
        }
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(accent, lineWidth: style == 3 ? 1 : 3) }
    }

    private var perforation: some View {
        Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1)
            .opacity(dark ? 0.34 : 0.23).accessibilityHidden(true)
    }
}

struct RecapView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var purchase: Purchases
    @EnvironmentObject private var route: Router
    @State private var choice = 0
    @State private var vertical = false
    @State private var layoutID: UUID?

    private var shows: [Show] {
        store.archive.shows.filter { $0.status == .attended && $0.day.year == route.year }
    }
    private var layouts: [Work] { store.archive.library.filter { $0.kind == .layout && $0.scope == "annual" } }
    private var layout: Work? { layouts.first { $0.id == layoutID } }
    private var venueGroups: [(key: String, value: [Show])] {
        Dictionary(grouping: shows.filter { !$0.venue.isEmpty && !$0.isStream }, by: \.venue)
            .sorted { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "recap", subtitle: L("share.preview")) { yearMenu }
            if shows.isEmpty {
                StateCard(art: 7, title: "state.year", action: "switch.year", id: "state-year", fill: Theme.yellow.opacity(0.35)) {
                    if let existing = store.archive.shows.filter({ $0.status == .attended }).map(\.day.year).max() {
                        route.year = existing
                    }
                }
            } else { poster() }
            Button { route.present(.fields) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("share.fields")).font(.subheadline.bold())
                    Text(fieldsSummary).minor()
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).card(padding: 9)
            }.buttonStyle(.plain).accessibilityIdentifier("recap-fields")
            if !store.archive.milestones.isEmpty {
                Text(L("milestone")).font(.headline)
                ForEach(store.archive.milestones) { milestone in
                    LineButton(title: markTitle(milestone), sub: L("milestone.create"), icon: "star.fill",
                               id: "recap-\(milestone.id)", gold: true) { route.present(.milestone(milestone)) }
                }
            }
            if !shows.isEmpty {
                Action(title: "share", icon: "square.and.arrow.up", id: "recap-share") { share() }
                Button(CardShare.hashtags) { UIPasteboard.general.string = CardShare.hashtags }
                    .font(.caption).frame(minHeight: 44).accessibilityIdentifier("recap-hashtags")
                controls
                if !venueGroups.isEmpty {
                    DisclosureGroup(L("recap.venues")) {
                        ForEach(venueGroups, id: \.key) { item in
                            LineButton(title: item.key, icon: "mappin", id: "recap-venue-\(item.key)",
                                       value: fmt("times.value", item.value.count)) { route.show(.venue(item.key)) }
                        }
                    }.accessibilityIdentifier("recap-venue-list").card()
                }
                let fees = money(store.archive.totals(shows))
                if !fees.isEmpty { Text(L("expenses") + "  " + fees).minor().card() }
            }
            LineButton(title: L("statistics"), icon: "chart.bar", id: "recap-statistics") { route.show(.statistics) }
            LineButton(title: L("song.index"), icon: "music.note.list", id: "recap-songs") { route.show(.songs) }
            LineButton(title: L("travel"), icon: "map", id: "recap-trips") { route.show(.trips) }
        }.screen()
    }

    private var fieldsSummary: String {
        let list = [route.fields.expenses ? L("expenses") : nil,
                    route.fields.ticketPrice ? L("ticket.price") : nil,
                    route.fields.seat ? L("seat") : nil, route.fields.companions ? L("companions") : nil].compactMap { $0 }
        return list.isEmpty ? L("share.private") : list.joined(separator: " · ")
    }

    private var yearMenu: some View {
        Menu {
            ForEach(Array(Set(store.archive.shows.map(\.day.year) + [route.year, route.year - 1])).sorted(by: >), id: \.self) { year in
                Button(String(year)) { route.year = year }.accessibilityIdentifier("recap-year-\(year)")
            }
        } label: {
            Label(String(route.year), systemImage: "chevron.down").font(.caption.bold())
                .frame(minWidth: 55, minHeight: 44).background(Theme.surface, in: RoundedRectangle(cornerRadius: 13))
        }.accessibilityIdentifier("recap-year")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 5) {
            StylePicker(choice: $choice, layoutID: $layoutID, layouts: layouts)
            Toggle(L("portrait.card"), isOn: $vertical).accessibilityIdentifier("recap-portrait")
        }.card()
    }

    private func poster(export: Bool = false) -> Poster {
        let latest = shows.max { $0.day < $1.day }
        let distance = store.archive.travel(shows).compactMap(\.kilometers)
        var lines: [PosterLine] = []
        if shows.count <= 2, let latest {
            lines.append(PosterLine(id: "favorite", title: latest.day.text, value: latest.title))
        }
        let modules = layout?.modules ?? ["venues", "topVenue", "distance", "expenses"]
        for key in modules {
            switch key {
            case "venues" where !venueGroups.isEmpty:
                lines.append(PosterLine(id: key, title: L("recap.venues"), value: fmt("venues.value", venueGroups.count)))
            case "topVenue" where !venueGroups.isEmpty:
                let venue = venueGroups[0]
                lines.append(PosterLine(id: key, title: venue.key, value: fmt("times.value", venue.value.count)))
            case "distance" where !distance.isEmpty:
                lines.append(PosterLine(id: key, title: L("distance"), value: distance.reduce(0, +).formatted(.number.precision(.fractionLength(0...1))) + " km"))
            case "expenses" where route.fields.expenses:
                let total = money(store.archive.totals(shows))
                if !total.isEmpty { lines.append(PosterLine(id: key, title: L("expenses"), value: total)) }
            default: break
            }
        }
        if route.fields.ticketPrice {
            let values = money(Archive.money(shows.flatMap(\.expenses).filter { $0.category == "ticket" }))
            if !values.isEmpty { lines.append(PosterLine(id: "prices", title: L("ticket.price"), value: values)) }
        }
        if route.fields.seat, let latest, !latest.seat.isEmpty {
            lines.append(PosterLine(id: "seat", title: L("seat"), value: latest.seat))
        }
        if route.fields.companions, let latest, !latest.companions.isEmpty {
            lines.append(PosterLine(id: "companions", title: L("companions"), value: latest.companions))
        }
        return Poster(title: L(shows.count <= 2 ? "recap.light" : "recap.title"), eyebrow: fmt("year.value", route.year),
                      count: shows.count, lines: lines, style: layout?.layout ?? choice, vertical: vertical,
                      color: layout?.color ?? "2B4C9B", pattern: layout?.pattern ?? "none",
                      sticker: layout?.artwork.flatMap { UIImage(data: $0) }, expanded: export)
    }

    private func share() {
        do {
            let view = poster(export: true).frame(width: 350)
            let name = "LiveLog-\(route.year)"
            let data = try CardShare.png(view)
            let file = layout == nil && choice != 0
                ? try store.renderCard(.annualStyle, data: data, name: name, pro: purchase.pro)
                : try CardShare.file(data, name, ext: "png")
            route.present(.share([file, CardShare.message]))
        } catch LogError.locked { route.present(.paywall) }
        catch { store.report(error) }
    }
}

struct StylePicker: View {
    @Binding var choice: Int
    @Binding var layoutID: UUID?
    let layouts: [Work]

    var body: some View {
        HStack {
            Picker(L("style"), selection: $choice) {
                ForEach(0..<6) { Text(L("style.\($0)")).tag($0) }
            }.accessibilityIdentifier("style-preset")
                .onChange(of: choice) { _, _ in layoutID = nil }
            if !layouts.isEmpty {
                Picker(L("library"), selection: $layoutID) {
                    Text(L("default")).tag(UUID?.none)
                    ForEach(layouts) { Text($0.name).tag(Optional($0.id)) }
                }.accessibilityIdentifier("style-library")
            }
        }
    }
}

struct PrivacyFields: View {
    @EnvironmentObject private var route: Router
    var body: some View {
        Form {
            Toggle(L("expenses"), isOn: $route.fields.expenses).accessibilityIdentifier("share-fees")
            Toggle(L("ticket.price"), isOn: $route.fields.ticketPrice).accessibilityIdentifier("share-price")
            Toggle(L("seat"), isOn: $route.fields.seat).accessibilityIdentifier("share-seat")
            Toggle(L("companions"), isOn: $route.fields.companions).accessibilityIdentifier("share-companions")
        }.modifier(PanelToolbar(title: "share.fields"))
    }
}

func markTitle(_ mark: Milestone) -> String {
    if let venue = mark.venue { return venue + " · " + fmt("times.value", mark.count) }
    return fmt("milestone.total", mark.count)
}

struct SingleCardView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var purchase: Purchases
    let id: UUID
    @State private var fields = ShareFields()
    @State private var choice = 0
    @State private var vertical = false
    @State private var layoutID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let show = store.archive.shows.first(where: { $0.id == id }) {
                poster(show)
                StylePicker(choice: $choice, layoutID: $layoutID, layouts: store.archive.library.filter {
                    $0.kind == .layout && $0.scope == "single"
                })
                Toggle(L("portrait.card"), isOn: $vertical).accessibilityIdentifier("single-portrait")
                Toggle(L("expenses"), isOn: $fields.expenses).accessibilityIdentifier("single-fees")
                Toggle(L("ticket.price"), isOn: $fields.ticketPrice).accessibilityIdentifier("single-price")
                Toggle(L("seat"), isOn: $fields.seat).accessibilityIdentifier("single-seat")
                Toggle(L("companions"), isOn: $fields.companions).accessibilityIdentifier("single-companions")
                Action(title: "share", icon: "square.and.arrow.up", id: "single-share") {
                    do {
                        let data = try CardShare.png(poster(show, export: true).frame(width: 350))
                        let file = layoutID == nil && show.ticket == nil && choice != 0
                            ? try store.renderCard(.singleStyle, data: data, name: show.title, pro: purchase.pro)
                            : try CardShare.file(data, show.title, ext: "png")
                        route.present(.share([file, CardShare.message]))
                    } catch LogError.locked { route.present(.paywall) }
                    catch { store.report(error) }
                }
            }
        }.screen().modifier(PanelToolbar(title: "card.single"))
    }

    private func poster(_ show: Show, export: Bool = false) -> Poster {
        let facts = CardFacts(show, fields: fields)
        let work = store.archive.library.first { $0.id == (layoutID ?? show.ticket) }
        let values = [("expenses", facts.fee.map(money)), ("ticket.price", facts.price.map(money)),
                      ("seat", facts.seat), ("companions", facts.companions)]
        let lines = values.compactMap { key, value -> PosterLine? in
            guard let value, !value.isEmpty else { return nil }
            return PosterLine(id: key, title: L(key), value: value)
        }
        return Poster(title: facts.title, eyebrow: facts.subtitle, lines: lines, style: work?.layout ?? choice,
                      vertical: vertical, color: work?.color ?? (show.color.isEmpty ? "2B4C9B" : show.color),
                      pattern: work?.pattern ?? "none", sticker: work?.artwork.flatMap { UIImage(data: $0) },
                      commemorative: show.ticket != nil, expanded: export)
    }
}

struct MilestoneView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    let milestone: Milestone
    @State private var layout: UUID?
    private var work: Work? { store.archive.library.first { $0.id == layout } }
    private var poster: Poster {
        Poster(title: markTitle(milestone), eyebrow: L("milestone"), count: milestone.count, style: work?.layout ?? 0,
               color: work?.color ?? "2B4C9B", pattern: work?.pattern ?? "none",
               sticker: work?.artwork.flatMap { UIImage(data: $0) }, symbol: "star.fill", expanded: true)
    }

    var body: some View {
        VStack(spacing: 13) {
            poster
            Picker(L("library"), selection: $layout) {
                Text(L("default")).tag(UUID?.none)
                ForEach(store.archive.library.filter { $0.kind == .layout && $0.scope == "milestone" }) {
                    Text($0.name).tag(Optional($0.id))
                }
            }.accessibilityIdentifier("milestone-style")
            Action(title: "share", icon: "square.and.arrow.up", id: "milestone-share") {
                do {
                    let file = try CardShare.file(CardShare.png(poster.frame(width: 350)), "LiveLog-\(milestone.id)", ext: "png")
                    route.present(.share([file, CardShare.message]))
                } catch { store.report(error) }
            }
        }.screen().modifier(PanelToolbar(title: "milestone"))
    }
}
