
import SwiftUI
import MusicKit
import MediaPlayer
import UIKit

struct StatisticsView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var purchase: Purchases
    @State private var advancedYear: Int?
    @State private var year = 0

    private var done: [Show] {
        store.archive.shows.filter { $0.status == .attended && (year == 0 || $0.day.year == year) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Header(title: "statistics") {
                Picker(L("year"), selection: $year) {
                    Text(L("all.years")).tag(0)
                    ForEach(Array(Set(store.archive.shows.map(\.day.year))).sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
                }.accessibilityIdentifier("stats-year")
            }
            group("stats.total", lines: [fmt("times.value", done.count)])
            group("stats.month", lines: frequencies(done.map { String($0.day.text.prefix(7)) }, chronological: true))
            group("stats.year", lines: frequencies(done.map { String($0.day.year) }, chronological: true))
            group("expenses", lines: [money(store.archive.totals(done))])
            if advancedYear == year || purchase.pro || store.archive.premiumArtifacts?.contains(snapshotKey) == true { detail }
            else {
                Action(title: "stats.advanced", icon: "chart.bar", id: "stats-advanced") {
                    do {
                        let key = snapshotKey
                        try store.feature(.statistics, pro: purchase.pro) { next in
                            var artifacts = next.premiumArtifacts ?? []
                            artifacts.insert(key)
                            next.premiumArtifacts = artifacts
                        }
                        advancedYear = year
                    } catch LogError.locked { route.present(.paywall) }
                    catch { store.report(error) }
                }
            }
        }.screen().navigationBarTitleDisplayMode(.inline)
    }

    private var snapshotKey: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let shows = (try? encoder.encode(done)) ?? Data()
        let trips = (try? encoder.encode(store.archive.travel(done))) ?? Data()
        let entries = store.archive.entries.filter { year == 0 || $0.show.day.year == year }
        let lottery = (try? encoder.encode(entries)) ?? Data()
        return "stats:\(year):" + Transfer.digest(shows + trips + lottery)
    }

    @ViewBuilder private var detail: some View {
        let archive = store.archive
        let songs = done.flatMap(\.songs).filter { !["mc", "rehearsal"].contains($0.kind) && !$0.title.isEmpty }
        let virtual = done.filter { !$0.isStream }
        let names = Set(done.flatMap(\.artists))
        let allCosts = done.flatMap(\.expenses) + archive.travel(done).flatMap(\.expenses)
        let months = Dictionary(grouping: done) { String($0.day.text.prefix(7)) }
        let entries = archive.entries.filter { year == 0 || $0.show.day.year == year }
        let wins = entries.filter { [.won, .paid].contains($0.status) }.count
        let closed = wins + entries.filter { $0.status == .lost }.count
        group("venue", lines: frequencies(virtual.map(\.venue)))
        group("artists", lines: frequencies(done.flatMap { Array(Set($0.artists)) }))
        group("song.index", lines: frequencies(songs.map(\.title)))
        group("stats.uniqueSongs", lines: [String(Set(songs.map(\.title)).count)])
        group("stats.first", lines: names.sorted().compactMap { name in
            done.filter { $0.artists.contains(name) }.map(\.day).min().map { name + " · " + $0.text }
        })
        heatmap
        group("category", lines: frequencies(done.map { categoryName($0.category) }))
        group("city", lines: frequencies(virtual.map(\.city)))
        group("stats.feeKinds", lines: Dictionary(grouping: allCosts, by: \.category).keys.sorted().compactMap { key in
            let total = money(Archive.money(allCosts.filter { $0.category == key }))
            return total.isEmpty ? nil : expenseName(key) + " · " + total
        })
        group("stats.costTrend", lines: timeline(months))
        group("ticket.price", lines: [money(Archive.money(allCosts.filter { $0.category == "ticket" }))])
        group("distance", lines: archive.travel(done).compactMap { trip in
            trip.kilometers.map { trip.name + " · " + $0.formatted(.number.precision(.fractionLength(0...1))) + " km" }
        })
        group("stats.rate", lines: closed == 0 ? [] : [(Double(wins) / Double(closed)).formatted(.percent.precision(.fractionLength(1)))])
        group("weather", lines: frequencies(done.map(\.weather)))
        let temperatures = done.compactMap(\.temperature)
        group("temperature", lines: temperatures.isEmpty ? [] : [
            fmt("stats.average", (temperatures.reduce(0, +) / Double(temperatures.count)).formatted(.number.precision(.fractionLength(0...1))) + " °C"),
            "\(temperatures.min()!.formatted())–\(temperatures.max()!.formatted()) °C"
        ])
    }

    private var heatmap: some View {
        let visibleYear = year == 0 ? (done.map(\.day.year).max() ?? LocalDay.today(in: TimeZone.current.identifier).year) : year
        let counts = Dictionary(grouping: done.filter { $0.day.year == visibleYear && $0.day.day > 0 }, by: \.day)
        let first = try! LocalDay(year: visibleYear, month: 1, day: 1)
        let dates = (0..<366).compactMap { try? first.advanced($0) }.filter { $0.year == visibleYear }
        return VStack(alignment: .leading, spacing: 7) {
            Text(L("stats.heat")).font(.headline)
            Text(String(visibleYear)).minor()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 21), spacing: 2) {
                ForEach(dates, id: \.self) { date in
                    let count = counts[date]?.count ?? 0
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Theme.blue.opacity(count == 0 ? 0.08 : min(0.9, 0.25 + Double(count) / 6)))
                        .aspectRatio(1, contentMode: .fit)
                        .accessibilityLabel(date.text + " " + fmt("times.value", count))
                }
            }
        }.card()
    }

    private func timeline(_ month: [String: [Show]]) -> [String] {
        var used = Set<UUID>()
        return month.keys.sorted().compactMap { key in
            let events = month[key] ?? []
            let trips = store.archive.travel(events).filter { used.insert($0.id).inserted }
            let sum = money(Archive.money(events.flatMap(\.expenses) + trips.flatMap(\.expenses)))
            return sum.isEmpty ? nil : key + " · " + sum
        }
    }

    private func frequencies(_ values: [String], chronological: Bool = false) -> [String] {
        let groups = Dictionary(grouping: values.filter { !$0.isEmpty }, by: { $0 })
        return groups.keys.sorted {
            if chronological || groups[$0]!.count == groups[$1]!.count { return $0 < $1 }
            return groups[$0]!.count > groups[$1]!.count
        }.map { $0 + " · " + fmt("times.value", groups[$0]!.count) }
    }

    private func group(_ key: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L(key)).font(.headline)
            ForEach(Array(lines.filter { !$0.isEmpty }.enumerated()), id: \.offset) { item in Text(item.element).minor() }
            if lines.allSatisfy(\.isEmpty) { Text(L("unset")).minor() }
        }.frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

struct SongIndex: View {
    @EnvironmentObject private var store: LogStore
    @State private var query = ""
    var body: some View {
        let songs = store.archive.shows.filter { $0.status == .attended }.flatMap(\.songs)
            .filter { !["mc", "rehearsal"].contains($0.kind) && !$0.title.isEmpty &&
                (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query)) }
        let groups = Dictionary(grouping: songs) { [$0.title, $0.artist].filter { !$0.isEmpty }.joined(separator: " · ") }
        VStack(alignment: .leading, spacing: 9) {
            TextField(L("search"), text: $query).textFieldStyle(.roundedBorder).accessibilityIdentifier("songs-search")
            ForEach(groups.sorted { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count }, id: \.key) { item in
                HStack {
                    Glyph(icon: "music.note")
                    Text(item.key).font(.subheadline.bold())
                    Spacer()
                    if item.value.contains(where: \.first) { Text(L("song.first")).font(.caption) }
                    Text(fmt("times.value", item.value.count)).minor()
                }.card()
            }
        }.screen().navigationTitle(L("song.index")).navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    let id: UUID
    @State private var matches: [(title: String, artist: String, id: String)] = []
    @State private var missing: [String] = []
    @State private var busy = false

    private var show: Show? { store.archive.shows.first { $0.id == id } }
    private var songs: [Song] { show?.songs ?? [] }
    private var playlist: [Song] { songs.filter { !["mc", "rehearsal"].contains($0.kind) && !$0.title.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(songs) { song in
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title).font(.headline)
                    Text([song.stage, song.artist, L("song." + song.kind), song.first ? L("song.first") : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · ")).minor()
                }.frame(maxWidth: .infinity, alignment: .leading).card()
            }
            Action(title: "copy", icon: "doc.on.doc", id: "playlist-copy", primary: false) {
                UIPasteboard.general.string = playlist.map(\.title).joined(separator: "\n")
            }
            Action(title: "playlist.save", icon: "doc", id: "playlist-file", primary: false) {
                do {
                    let file = try CardShare.file(Data(playlist.map(\.title).joined(separator: "\n").utf8), show?.title ?? "playlist", ext: "txt")
                    route.present(.share([file]))
                } catch { store.report(error) }
            }
            Action(title: "music.search", icon: "music.note", id: "playlist-search") { Task { await search() } }
                .disabled(busy || playlist.isEmpty)
            if !missing.isEmpty { Text(L("music.missing") + " " + missing.joined(separator: " · ")).minor() }
            ForEach(Array(matches.enumerated()), id: \.offset) { record in
                HStack {
                    Text(record.element.title + " · " + record.element.artist)
                    Spacer()
                    Button(L("delete"), role: .destructive) { matches.remove(at: record.offset) }
                        .accessibilityIdentifier("playlist-remove-\(record.offset)")
                }.card()
            }
            if !matches.isEmpty {
                Action(title: "music.save", icon: "checkmark", id: "playlist-apple") { Task { await createPlaylist() } }
                    .disabled(busy)
            }
        }.screen().modifier(PanelToolbar(title: "setlist"))
    }

    private func search() async {
        busy = true
        defer { busy = false }
        matches = []; missing = []
        guard await MusicAuthorization.request() == .authorized else { store.issue = "music.denied"; return }
        do {
            for item in playlist {
                let query = [item.title, item.artist].filter { !$0.isEmpty }.joined(separator: " ")
                var request = MusicCatalogSearchRequest(term: query, types: [MusicKit.Song.self])
                request.limit = 8
                let result = try await request.response()
                if let song = result.songs.first(where: {
                    $0.title.compare(item.title, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
                    && (item.artist.isEmpty || $0.artistName.localizedCaseInsensitiveContains(item.artist))
                }) {
                    matches.append((song.title, song.artistName, song.id.rawValue))
                } else { missing.append(item.title) }
            }
        } catch { store.issue = "music.failed" }
    }

    private func createPlaylist() async {
        busy = true
        defer { busy = false }
        let title = show?.title ?? L("setlist")
        let snapshot = matches.map(\.id)
        do {
            let list: MPMediaPlaylist = try await withCheckedThrowingContinuation { continuation in
                MPMediaLibrary.default().getPlaylist(with: UUID(), creationMetadata: MPMediaPlaylistCreationMetadata(name: title)) { list, error in
                    if let list { continuation.resume(returning: list) }
                    else { continuation.resume(throwing: error ?? LogError.invalid) }
                }
            }
            for product in snapshot {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    list.addItem(withProductID: product) { error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume() }
                    }
                }
            }
            store.issue = "music.saved"
        } catch { store.issue = "music.failed" }
    }
}

struct TripsView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    private var groups: [String: [Show]] {
        Dictionary(grouping: store.archive.shows.filter { $0.status == .attended && !$0.city.isEmpty && !$0.isStream }, by: \.city)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Header(title: "travel") {
                IconAction(title: "add", icon: "plus", id: "trip-add") { route.present(.trip(Trip())) }
            }
            ForEach(store.archive.trips) { trip in
                let info = trip.kilometers.map {
                    $0.formatted(.number.precision(.fractionLength(0...1))) + " km · " + L(trip.distance == nil ? "trip.estimated" : "trip.manual")
                } ?? L("unset")
                LineButton(title: trip.name, sub: info, icon: "location", id: "trip-\(trip.id)") { route.present(.trip(trip)) }
            }
            if !groups.isEmpty {
                Text(L("trip.map")).font(.headline)
                tripMap
                ForEach(groups.keys.sorted(), id: \.self) { city in
                    HStack {
                        Glyph(icon: "mappin")
                        Text(city).font(.subheadline.bold())
                        Spacer()
                        Text(fmt("times.value", groups[city]?.count ?? 0)).minor()
                    }.card()
                }
            }
        }.screen().navigationBarTitleDisplayMode(.inline)
    }

    private var tripMap: some View {
        GeometryReader { proxy in
            let sites = store.archive.trips.filter { $0.estimated != nil }
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(Theme.tint)
                if sites.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(Array(groups.keys.sorted().prefix(6)), id: \.self) { _ in Glyph(icon: "mappin.circle") }
                    }
                }
                ForEach(sites) { trip in
                    let x = ((trip.toLon ?? 0) + 180) / 360
                    let y = (90 - (trip.toLat ?? 0)) / 180
                    Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.blue)
                        .position(x: 14 + x * (proxy.size.width - 28), y: 14 + y * (proxy.size.height - 28))
                        .accessibilityLabel(trip.name)
                }
            }
        }.frame(height: 120)
    }
}

struct TripEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State var trip: Trip

    var body: some View {
        Form {
            Field(key: "name", text: $trip.name)
            number("distance", \.distance)
            Section(L("trip.coordinates")) {
                number("trip.fromLat", \.fromLat)
                number("trip.fromLon", \.fromLon)
                number("trip.toLat", \.toLat)
                number("trip.toLon", \.toLon)
                if let estimate = trip.estimated {
                    Text(L("trip.estimated") + " · " + estimate.formatted(.number.precision(.fractionLength(0...1))) + " km")
                }
            }
            Section(L("expenses")) {
                ExpenseEditor(expenses: $trip.expenses, categories: store.archive.expenseCategories)
            }
        }.modifier(PanelToolbar(title: "trip"))
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button(L("save")) { save() }.accessibilityIdentifier("trip-save")
            } }
    }

    private func number(_ key: String, _ path: WritableKeyPath<Trip, Double?>) -> some View {
        DecimalField(key: key, value: Binding(
            get: { trip[keyPath: path].flatMap { $0.isFinite ? Decimal($0) : nil } },
            set: { trip[keyPath: path] = $0.map { NSDecimalNumber(decimal: $0).doubleValue } }
        ))
    }

    private func save() {
        do {
            let coords = [trip.fromLat, trip.fromLon, trip.toLat, trip.toLon]
            guard !trip.name.isEmpty, trip.expenses.allSatisfy(\.valid), (trip.distance ?? 0).isFinite,
                  (trip.distance ?? 0) >= 0, coords.allSatisfy({ $0?.isFinite != false }),
                  coords.allSatisfy({ $0 == nil }) || trip.estimated != nil else { throw LogError.invalid }
            try store.modify { next in
                if let index = next.trips.firstIndex(where: { $0.id == self.trip.id }) { next.trips[index] = self.trip }
                else { next.trips.append(self.trip) }
            }
            route.panel = nil
        } catch { store.report(error) }
    }
}

struct VenueHistory: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    let venue: String
    @State private var alias = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Header(title: "venue.history", subtitle: venue) { EmptyView() }
            Field(key: "alias", text: $alias).textFieldStyle(.roundedBorder)
            Button(L("save")) {
                do { try store.modify { $0.aliases[self.venue] = self.alias } } catch { store.report(error) }
            }.accessibilityIdentifier("venue-alias")
            ForEach(store.archive.shows.filter { $0.venue == venue }
                .sorted { $0.day > $1.day }) { show in
                Button { route.show(.show(show.id)) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(show.title).font(.headline)
                            Text(show.day.text + " · " + optional(show.seat)).minor()
                        }
                        Spacer()
                        SeatMap(pin: show.pin, photo: store.image(show.photos.first { $0.id == show.pin?.photo }),
                                diagram: store.archive.library.first { $0.id == show.pin?.diagram }?.artwork.flatMap { UIImage(data: $0) },
                                map: show.pin?.map ?? "arena").frame(width: 95, height: 63).allowsHitTesting(false)
                    }.card()
                }.buttonStyle(.plain).accessibilityIdentifier("venue-show-\(show.id)")
            }
        }.screen().navigationBarTitleDisplayMode(.inline).onAppear { alias = store.archive.aliases[venue] ?? "" }
    }
}

struct WishesView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Field(key: "title", text: $text).textFieldStyle(.roundedBorder)
            Action(title: "add", icon: "plus", id: "wishes-add") {
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                do { try store.modify { $0.wished.append(self.text) }; text = "" } catch { store.report(error) }
            }
            ForEach(Array(store.archive.wished.enumerated()), id: \.offset) { item in
                HStack {
                    LineButton(title: item.element, icon: "heart", id: "wish-\(item.offset)") {
                        route.present(.show(Show(title: item.element, status: .planned), true))
                    }
                    Button(role: .destructive) {
                        do { try store.modify { $0.wished.remove(at: item.offset) } } catch { store.report(error) }
                    } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                        .accessibilityLabel(L("delete")).accessibilityIdentifier("wish-delete-\(item.offset)")
                }
            }
        }.screen().navigationTitle(L("wishes")).navigationBarTitleDisplayMode(.inline)
    }
}
