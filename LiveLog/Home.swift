
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    private var next: Show? {
        store.archive.shows.filter { $0.status == .planned && $0.day >= $0.sameDayToday }
            .min { ($0.day, $0.time) < ($1.day, $1.time) }
    }
    private var recent: Show? {
        store.archive.shows.filter { $0.status == .attended }.max { $0.day < $1.day }
    }
    private var count: Int {
        store.archive.shows.filter { $0.status == .attended && $0.day.year == $0.sameDayToday.year }.count
    }
    private var due: Entry? {
        store.archive.entries.filter { $0.status == .won && ($0.deadline?.timeIntervalSinceNow ?? .infinity) < 172800 }
            .min { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Header(title: "app", subtitle: Date.now.formatted(.dateTime.month().day().weekday())) {
                IconAction(title: "settings", icon: "gearshape", id: "home-settings") { route.show(.settings) }
            }
            if let next { ticket(next) }
            else if store.archive.shows.isEmpty {
                StateCard(art: 1, title: "state.empty", action: "add.show", id: "state-empty") { add() }
            } else {
                StateCard(art: 8, title: "state.noNext", action: "add.plan", id: "state-no-next") { add(planned: true) }
            }

            if let due, let date = due.deadline {
                Button { route.openPayment(due.id) } label: {
                    HStack(spacing: 10) {
                        if date < .now { Illustration(id: 4).frame(width: 39, height: 39) }
                        else {
                            Image(systemName: "clock.badge.exclamationmark").frame(width: 38, height: 38)
                                .background(Theme.coral.opacity(0.35), in: RoundedRectangle(cornerRadius: 11))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(date < .now ? L("state.overdue") : fmt("due.by", stamp(date, zone: due.show.zone)))
                                .font(.subheadline.bold())
                            Text(due.show.title).font(.caption)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .frame(minHeight: 45).padding(9)
                    .foregroundStyle(Theme.red).background(Theme.paleCoral, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).accessibilityIdentifier("home-payment")
            }

            HStack {
                quick("calendar", "calendar", "home-calendar") { route.calendar = true; route.go(.record) }
                quick("recap", "chart.bar.xaxis", "home-recap", gold: true) { route.go(.recap) }
            }

            HStack {
                Text(L("recent")).font(.headline)
                Spacer()
                Button(L("see.records")) { route.calendar = false; route.go(.record) }
                    .font(.caption.bold()).frame(minHeight: 44).accessibilityIdentifier("home-records")
            }
            if let recent {
                Button { route.show(.show(recent.id)) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 2) {
                            if recent.photos.isEmpty {
                                Glyph(icon: recent.isStream ? "play.rectangle" : "ticket").frame(maxWidth: .infinity)
                            }
                            ForEach(recent.photos.prefix(3)) { item in
                                ShowImage(image: store.image(item), height: 74)
                            }
                        }
                        HStack {
                            Text(recent.day.text).foregroundStyle(Theme.blue)
                            Text(recent.title).foregroundStyle(Theme.ink)
                        }.font(.caption.bold()).padding(9)
                    }
                    .card(padding: 0)
                    .clipShape(RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(.plain).accessibilityIdentifier("home-recent")
            }
            Action(title: "add.show", icon: "plus", id: "home-add") { add() }
            if let notice = store.notice {
                LineButton(title: fmt("milestone.total", notice.count), sub: L("milestone.create"), icon: "star.fill",
                           id: "home-milestone", gold: true) {
                    store.notice = nil
                    route.present(.milestone(notice))
                }
            }
        }.screen()
    }

    private func add(planned: Bool = false) {
        route.present(.show(Show(status: planned ? .planned : .attended), true))
    }

    private func quick(_ title: String, _ icon: String, _ id: String, gold: Bool = false,
                       run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 7) {
                Glyph(icon: icon, gold: gold)
                Text(L(title)).font(.subheadline.bold()).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }.frame(minHeight: 45).card(padding: 8)
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private func ticket(_ show: Show) -> some View {
        let days = LocalDay.calendar.dateComponents([.day], from: show.sameDayToday.date, to: show.day.date).day ?? 0
        return Button { route.show(.show(show.id)) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L(recent == nil ? "state.firstPlan" : "next")).font(.caption.bold())
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(L("count.before")).font(.subheadline.weight(.semibold))
                        Text("\(days)").font(.system(size: 49, weight: .heavy, design: .rounded)).monospacedDigit()
                        Text(L("count.days")).font(.subheadline.weight(.semibold))
                    }
                    Text(show.title).font(.headline)
                    Text([show.day.text, show.time, show.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.white.opacity(0.86))
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topTrailing) {
                    if recent == nil { Illustration(id: 2).frame(width: 58, height: 58).padding(7) }
                }
                Rectangle().stroke(Theme.night.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .frame(width: 1).accessibilityHidden(true)
                VStack(spacing: 2) {
                    Text(L("this.year")).font(.caption2.bold())
                    Text("\(count)").font(.system(size: 40, weight: .heavy, design: .rounded))
                    Text(L("times")).font(.caption2.bold())
                }.multilineTextAlignment(.center)
                    .frame(width: 84).frame(maxHeight: .infinity)
                    .background(Theme.yellow).foregroundStyle(Theme.night)
            }
            .frame(minHeight: 171)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.white).background(
                LinearGradient(stops: [.init(color: Color(rgb: 0x20386D), location: 0),
                                       .init(color: Theme.night, location: 0.78)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .mask(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 18)
                    .overlay(alignment: .topTrailing) { Circle().frame(width: 20).offset(x: -74, y: -10).blendMode(.destinationOut) }
                    .overlay(alignment: .bottomTrailing) { Circle().frame(width: 20).offset(x: -74, y: 10).blendMode(.destinationOut) }
                    .compositingGroup()
            }
        }.buttonStyle(.plain).accessibilityIdentifier(recent == nil ? "state-planned" : "home-next")
    }
}

struct ShowImage: View {
    let image: UIImage?
    let height: CGFloat
    var body: some View {
        GeometryReader { proxy in
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: height).clipped()
            } else {
                Image(systemName: "ticket").font(.title2).foregroundStyle(Theme.blue)
                    .frame(width: proxy.size.width, height: height).background(Theme.tint)
            }
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}

struct RecordList: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var query = ""
    @State private var filter = "all"
    @State private var month = 0
    @State private var year = 0
    @State private var day = 0

    private var rows: [Show] {
        store.archive.shows.filter { show in
            let values = [show.title, show.venue, show.city, categoryName(show.category), show.companions,
                          show.tour, show.seat, show.notes, show.artists.joined(separator: " "),
                          show.tags.joined(separator: " "), show.songs.map(\.title).joined(separator: " ")]
            let searchable = values + values.compactMap { store.archive.aliases[$0] }
            return (query.isEmpty || searchable.contains { $0.localizedCaseInsensitiveContains(query) })
                && (year == 0 || show.day.year == year) && (month == 0 || show.day.month == month)
                && (day == 0 || show.day.day == day)
                && (filter == "all" || (filter == "favorite" ? show.favorite : show.status.rawValue == filter))
        }.sorted { ($0.day, $0.time) > ($1.day, $1.time) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "record") {
                IconAction(title: "add.show", icon: "plus", id: "record-add") {
                    route.present(.show(Show(status: .attended), true))
                }
            }
            TextField(L("search"), text: $query).textFieldStyle(.roundedBorder).accessibilityIdentifier("record-search")
            HStack {
                Picker(L("view"), selection: $route.calendar) {
                    Text(L("list")).tag(false)
                    Text(L("calendar")).tag(true)
                }.pickerStyle(.segmented).accessibilityIdentifier("record-mode")
                    .onChange(of: route.calendar) { _, value in if !value { day = 0 } }
                Picker(L("filter"), selection: $filter) {
                    Text(L("all")).tag("all")
                    ForEach(ShowStatus.allCases, id: \.self) { Text(L("show." + $0.rawValue)).tag($0.rawValue) }
                    Text(L("favorite")).tag("favorite")
                }.accessibilityIdentifier("record-filter")
            }
            HStack {
                Picker(L("year"), selection: $year) {
                    Text(L("all.years")).tag(0)
                    ForEach(Array(Set(store.archive.shows.map(\.day.year) + [route.year])).sorted(by: >), id: \.self) {
                        Text(String($0)).tag($0)
                    }
                }.accessibilityIdentifier("record-year")
                Picker(L("month"), selection: $month) {
                    Text(L("all.months")).tag(0)
                    ForEach(1...12, id: \.self) { Text(fmt("month.value", $0)).tag($0) }
                }.accessibilityIdentifier("record-month")
                if day != 0 {
                    Button(L("all.days")) { day = 0 }.accessibilityIdentifier("record-clear-day")
                }
            }
            if route.calendar { monthGrid }
            if rows.isEmpty { Text(L("no.results")).minor().card() }
            ForEach(rows) { show in
                LineButton(title: show.title, sub: [show.day.text, show.venue].filter { !$0.isEmpty }.joined(separator: " · "),
                           icon: "ticket", id: "record-result-\(show.id)", value: L("show." + show.status.rawValue)) {
                    route.show(.show(show.id))
                }
            }
        }.screen()
    }

    private var monthGrid: some View {
        let now = LocalDay.today(in: TimeZone.current.identifier)
        let y = year == 0 ? now.year : year
        let m = month == 0 ? now.month : month
        let date = (try! LocalDay(year: y, month: m, day: 1)).date
        let start = (LocalDay.calendar.component(.weekday, from: date) - Calendar.current.firstWeekday + 7) % 7
        let days = LocalDay.calendar.range(of: .day, in: .month, for: date)?.count ?? 31
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 7), spacing: 5) {
            ForEach((0..<7).map { -100 - $0 }, id: \.self) { key in
                Text(symbols[(-100 - key + Calendar.current.firstWeekday - 1) % 7]).font(.caption.bold())
            }
            ForEach((0..<start).map { -1 - $0 }, id: \.self) { _ in Color.clear.frame(height: 24) }
            ForEach(1...days, id: \.self) { value in
                Button {
                    year = y; month = m; day = day == value ? 0 : value
                } label: {
                    VStack(spacing: 2) {
                        Text("\(value)")
                        Circle().fill(store.archive.shows.contains {
                            $0.day.year == y && $0.day.month == m && $0.day.day == value
                        } ? Theme.blue : .clear).frame(width: 4, height: 4)
                    }.font(.caption).frame(maxWidth: .infinity, minHeight: 44)
                        .background(day == value ? Theme.tint : .clear, in: RoundedRectangle(cornerRadius: 7))
                }.buttonStyle(.plain).accessibilityIdentifier("calendar-day-\(value)")
            }
        }.card()
    }
}
