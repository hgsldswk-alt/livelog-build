
import SwiftUI
import PhotosUI
import Photos
import UniformTypeIdentifiers
import EventKit

struct DetailView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var purchase: Purchases
    @Environment(\.openURL) private var open
    let id: UUID
    @State private var selected: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var filePicker = false
    @State private var denied = false
    @State private var ignoreDenied = false
    @State private var mediaTag = "all"
    @State private var importing = false

    var body: some View {
        Group {
            if let show = store.archive.shows.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 11) {
                    Button {
                        _ = route.path.popLast()
                    } label: { Label(L("back"), systemImage: "chevron.left").font(.caption.bold()).frame(minHeight: 36) }
                        .accessibilityIdentifier("detail-back")
                    Header(title: "detail") {
                        IconAction(title: "edit", icon: "square.and.pencil", id: "detail-edit") {
                            route.present(.show(show, false))
                        }
                    }
                    hero(show)
                    facts(show)
                    if !show.isStream { seat(show) }
                    photos(show)
                    songs(show)
                    extras(show)
                }.screen()
            } else { Text(L("no.results")).minor() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .photosPicker(isPresented: $showPicker, selection: $selected, maxSelectionCount: nil, matching: .images)
        .onChange(of: selected) { _, items in if !items.isEmpty { Task { await add(items) } } }
        .fileImporter(isPresented: $filePicker, allowedContentTypes: [.image, .movie]) { result in
            do {
                let url = try result.get()
                let kind: Media.Kind = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true ? .video : .photo
                try store.addMedia([MediaTools.read(url)], kind: kind, showID: id, pro: purchase.pro)
            } catch LogError.locked { route.present(.paywall) }
            catch { store.report(error) }
        }
        .onAppear { denied = Launch.state == "denied" }
    }

    private func hero(_ show: Show) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover = show.coverPhoto {
                Button { route.present(.photo(id, cover)) } label: { ShowImage(image: store.image(cover), height: 142) }
                    .buttonStyle(.plain).accessibilityLabel(L("photo")).accessibilityIdentifier("detail-cover")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(show.title).font(.headline).foregroundStyle(.white)
                Text(([show.artists.joined(separator: " / "), show.day.text, show.time, show.venue])
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.white.opacity(0.87))
            }.frame(maxWidth: .infinity, alignment: .leading).padding(11)
                .padding(.top, show.coverPhoto == nil ? 25 : 0)
        }
        .background(Theme.night)
        .overlay(alignment: .topLeading) {
            Text(L("show." + show.status.rawValue)).font(.caption2.bold()).padding(5)
                .foregroundStyle(Theme.night).background(Theme.yellow, in: RoundedRectangle(cornerRadius: 6)).padding(9)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 17))
    }

    private func facts(_ show: Show) -> some View {
        HStack(alignment: .top, spacing: 7) {
            fact("seat", optional(show.seat))
            Rectangle().fill(Theme.line).frame(width: 1, height: 31).accessibilityHidden(true)
            fact("companions", optional(show.companions))
            Rectangle().fill(Theme.line).frame(width: 1, height: 31).accessibilityHidden(true)
            fact("expenses", optional(money(store.archive.totals([show]))))
        }.card()
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L(title)).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.subheadline.bold()).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func seat(_ show: Show) -> some View {
        Button { route.present(.pin(id)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("seat.pin")).font(.subheadline.bold())
                    Text(optional([show.seat, show.seatView].filter { !$0.isEmpty }.joined(separator: " · "))).minor()
                }
                Spacer()
                SeatMap(pin: show.pin, photo: store.image(show.photos.first { $0.id == show.pin?.photo }),
                        diagram: store.archive.library.first { $0.id == show.pin?.diagram }?.artwork.flatMap { UIImage(data: $0) },
                        map: show.pin?.map ?? "arena").frame(width: 110, height: 62).allowsHitTesting(false)
            }.card()
        }.buttonStyle(.plain).accessibilityIdentifier("detail-pin")
    }

    private func photos(_ show: Show) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(L("photo")).font(.headline)
                Spacer()
                Text(fmt("photos.count", show.photos.count)).minor().accessibilityIdentifier("detail-photo-count")
                Button {
                    #if DEBUG
                    if Launch.fixtureMedia {
                        do {
                            guard let url = Bundle.main.url(forResource: "demo-goods", withExtension: "jpg", subdirectory: "SeedMedia")
                                ?? Bundle.main.url(forResource: "demo-goods", withExtension: "jpg") else { throw LogError.media }
                            try store.addMedia([Data(contentsOf: url)], kind: .photo, showID: id, pro: purchase.pro)
                        } catch LogError.locked { route.present(.paywall) }
                        catch { store.report(error) }
                        return
                    }
                    #endif
                    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                    if !ignoreDenied && (Launch.state == "denied" || status == .denied || status == .restricted) {
                        denied = true
                    } else { showPicker = true }
                } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .accessibilityLabel(L("photo.add")).accessibilityIdentifier("detail-add-photo")
                    .disabled(importing)
                Menu {
                    Button(L("media.files")) { filePicker = true }.accessibilityIdentifier("detail-file")
                    Picker(L("media.tag"), selection: $mediaTag) {
                        Text(L("all")).tag("all")
                        ForEach(Media.tags, id: \.self) { Text(L("media." + $0)).tag($0) }
                    }.accessibilityIdentifier("detail-media-tag")
                } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }
                    .accessibilityLabel(L("media.tag")).accessibilityIdentifier("detail-media-menu")
            }
            if denied {
                VStack {
                    StateCard(art: 6, title: "state.denied", action: "open.settings", id: "state-denied") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { open(url) }
                    }
                    HStack {
                        Action(title: "photo.skip", icon: "text.alignleft", id: "photo-skip", primary: false) {
                            denied = false; ignoreDenied = true
                        }
                        Action(title: "media.files", icon: "folder", id: "photo-file", primary: false) { filePicker = true }
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 8) {
                ForEach(show.media.filter { mediaTag == "all" || $0.tag == mediaTag }) { item in
                    Button { route.present(.photo(id, item)) } label: {
                        VStack(spacing: 3) {
                            if item.kind == .photo { ShowImage(image: store.image(item), height: 67) }
                            else { Glyph(icon: "play.rectangle").frame(height: 67) }
                            Text(item.caption.isEmpty ? L("media." + item.tag) : item.caption)
                                .font(.caption2).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("detail-media-\(item.id)")
                }
            }
        }
    }

    private func songs(_ show: Show) -> some View {
        Button { route.present(.playlist(id)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(L("setlist")).font(.subheadline.bold())
                Text(optional(show.songs.enumerated().map { "\($0.offset + 1) \($0.element.title)" }.joined(separator: "   ")))
                    .minor().lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
        }.buttonStyle(.plain).accessibilityIdentifier("detail-setlist")
    }

    @ViewBuilder private func extras(_ show: Show) -> some View {
        Action(title: "next.day", icon: "plus.square.on.square", id: "detail-copy", primary: false) {
            do { route.present(.show(try show.nextDay(), true)) } catch { store.report(error) }
        }.contextMenu {
            Button(L("next.day.no.songs")) {
                do { route.present(.show(try show.nextDay(copySongs: false), true)) } catch { store.report(error) }
            }.accessibilityIdentifier("detail-copy-no-songs")
        }
        if !Show.categories.contains(show.category) {
            StateCard(art: 9, title: categoryName(show.category), action: "see.records", id: "state-unknown", fill: Theme.tint) {
                route.go(.record)
            }.overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Theme.blue, style: StrokeStyle(dash: [5, 4])) }
        }
        if show.status == .planned && show.day <= show.sameDayToday {
            Action(title: "show.attended", icon: "checkmark", id: "detail-attended") {
                var edited = show
                edited.status = .attended
                do { try store.save(edited) } catch { store.report(error) }
            }
        }
        if !show.notes.isEmpty || show.rating > 0 || !show.tags.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if show.rating > 0 { Text(String(repeating: "★", count: show.rating)).foregroundStyle(Theme.blue) }
                if !show.notes.isEmpty { Text(show.notes) }
                if !show.tags.isEmpty { Text(show.tags.joined(separator: " · ")).minor() }
            }.frame(maxWidth: .infinity, alignment: .leading).card()
        }
        if !show.expenses.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text(L("expenses")).font(.headline)
                ForEach(show.expenses) { expense in
                    HStack {
                        Text(expenseName(expense.category))
                        Spacer()
                        Text(optional(expense.share.map { money([expense.currency: $0]) } ?? ""))
                    }.font(.subheadline)
                }
            }.card()
        }
        if !show.weather.isEmpty || show.temperature != nil || show.trip != nil {
            let distance = store.archive.travel([show]).first?.kilometers.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) km" } ?? ""
            Text([show.weather, show.temperature.map { "\($0.formatted()) °C" } ?? "", distance]
                .filter { !$0.isEmpty }.joined(separator: " · ")).minor().card()
        }
        if !show.venue.isEmpty {
            LineButton(title: L("venue.history"), sub: show.venue, icon: "mappin.and.ellipse", id: "detail-venue") {
                route.show(.venue(show.venue))
            }
        }
        HStack {
            Action(title: "card.single", icon: "ticket", id: "detail-card", primary: false) { route.present(.card(id)) }
            Action(title: "send.show", icon: "square.and.arrow.up", id: "detail-share", primary: false) {
                route.present(.send(.show(PublicShow(show)), source: show.id))
            }
        }
        if let url = MediaTools.webURL(show.link) {
            Action(title: "ticket.info", icon: "link", id: "detail-link", primary: false) { open(url) }
        }
        Action(title: "calendar.add", icon: "calendar.badge.plus", id: "detail-calendar", primary: false) {
            Task { await addCalendar(show) }
        }
    }

    private func add(_ items: [PhotosPickerItem]) async {
        importing = true
        defer { importing = false; selected = [] }
        do {
            var blobs: [Data] = []
            for item in items {
                guard let blob = try await item.loadTransferable(type: Data.self) else { throw LogError.media }
                blobs.append(blob)
            }
            try store.addMedia(blobs, kind: .photo, showID: id, pro: purchase.pro)
        } catch LogError.locked { route.present(.paywall) }
        catch { store.report(error) }
    }

    private func addCalendar(_ show: Show) async {
        do {
            let calendar = EKEventStore()
            guard try await calendar.requestWriteOnlyAccessToEvents() else { throw LogError.invalid }
            let item = EKEvent(eventStore: calendar)
            item.calendar = calendar.defaultCalendarForNewEvents
            item.title = show.title
            item.isAllDay = show.time.isEmpty
            item.startDate = try show.day.instant(time: show.time.isEmpty ? "00:00" : show.time, zone: show.zone)
            item.endDate = item.startDate.addingTimeInterval(show.time.isEmpty ? 86400 : 7200)
            item.timeZone = TimeZone(identifier: show.zone)
            item.location = show.venue
            item.url = MediaTools.webURL(show.link)
            try calendar.save(item, span: .thisEvent)
            store.issue = "calendar.saved"
        } catch { store.report(error) }
    }
}
