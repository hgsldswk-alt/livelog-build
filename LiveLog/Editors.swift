
import SwiftUI
import PhotosUI

struct Field: View {
    let key: String
    @Binding var text: String
    var id: String { "field-" + key }
    var body: some View {
        TextField(L(key), text: $text).accessibilityIdentifier(id)
    }
}

struct DecimalField: View {
    let key: String
    @Binding var value: Decimal?
    @State private var text = ""
    @State private var valid = true

    var body: some View {
        VStack(alignment: .leading) {
            TextField(L(key), text: $text).keyboardType(.numbersAndPunctuation).accessibilityIdentifier("field-" + key)
                .onAppear { text = value.map { $0.formatted(.number.grouping(.never)) } ?? "" }
                .onChange(of: text) { _, raw in
                    let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    let separator = Locale.current.decimalSeparator ?? "."
                    let normalized = input.replacingOccurrences(of: separator, with: ".")
                    let parsed = normalized.range(of: #"^-?(\d+(\.\d*)?|\.\d+)$"#, options: .regularExpression)
                        .flatMap { Decimal(string: String(normalized[$0]), locale: Locale(identifier: "en_US_POSIX")) }
                    valid = input.isEmpty || parsed != nil
                    value = valid ? parsed : Decimal.nan
                }
            if !valid { Text(L("error.invalid")).font(.caption).foregroundStyle(Theme.muted) }
        }
    }
}

struct DateFields: View {
    @Binding var day: String
    @Binding var time: String
    @Binding var zone: String
    var body: some View {
        Field(key: "date.input", text: $day).keyboardType(.numbersAndPunctuation)
        Field(key: "time.input", text: $time).keyboardType(.numbersAndPunctuation)
        Picker(L("timezone"), selection: $zone) {
            ForEach(Array(Set(TimeZone.knownTimeZoneIdentifiers + [zone])).sorted(), id: \.self) { Text($0).tag($0) }
        }.accessibilityIdentifier("field-timezone")
        Button(L("today")) { day = LocalDay.today(in: zone).text }.accessibilityIdentifier("field-today")
    }
}

struct ShowEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var purchase: Purchases
    @State var show: Show
    let push: Bool
    var restoreColorChange = false
    @State private var day = ""
    @State private var artist = ""
    @State private var tags = ""
    @State private var copiedSet = ""
    @State private var reminder = false
    @State private var reminderDate = Date.now
    @State private var duplicate = false
    @State private var expenseCategory = ""
    @State private var searchColor = ""
    @State private var changeColor = false
    @State private var started = false
    @State private var editing = EditMode.inactive

    var body: some View {
        Form {
            Section(L("detail")) {
                Field(key: "title", text: $show.title)
                DateFields(day: $day, time: $show.time, zone: $show.zone)
                Picker(L("status"), selection: $show.status) {
                    ForEach(ShowStatus.allCases, id: \.self) { Text(L("show." + $0.rawValue)).tag($0) }
                }.accessibilityIdentifier("show-status")
                Picker(L("category"), selection: $show.category) {
                    ForEach(Array(Set(Show.categories + store.archive.library.filter { $0.kind == .category }.map(\.name) + [show.category]))
                        .sorted { categoryName($0) < categoryName($1) }, id: \.self) { Text(categoryName($0)).tag($0) }
                }.accessibilityIdentifier("show-category")
                templates
            }
            Section(L("details")) {
                Field(key: "artists", text: $artist)
                suggestions(artist, values: store.archive.shows.flatMap(\.artists), id: "artist") { value in
                    let parts = artist.split(separator: ",", omittingEmptySubsequences: false).dropLast()
                    artist = (parts.map(String.init) + [value]).joined(separator: ", ")
                }
                Field(key: "tour", text: $show.tour)
                if !show.isStream {
                    Field(key: "venue", text: $show.venue)
                    suggestions(show.venue, values: store.archive.shows.map(\.venue), id: "venue") { show.venue = $0 }
                }
                Field(key: "city", text: $show.city)
                Field(key: "companions", text: $show.companions)
                Field(key: "tags", text: $tags)
                Field(key: "link", text: $show.link).keyboardType(.URL).textInputAutocapitalization(.never)
                Field(key: "notes", text: $show.notes)
                Stepper(fmt("rating.value", show.rating), value: $show.rating, in: 0...5).accessibilityIdentifier("show-rating")
                Toggle(L("favorite"), isOn: $show.favorite).accessibilityIdentifier("show-favorite")
            }
            if !show.isStream { seat }
            songSection
            Section(L("expenses")) {
                ExpenseEditor(expenses: $show.expenses, categories: store.archive.expenseCategories)
                HStack {
                    Field(key: "expense.custom", text: $expenseCategory)
                    Button(L("add")) {
                        let name = expenseCategory.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        do {
                            try store.modify { next in
                                if !next.expenseCategories.contains(name) { next.expenseCategories.append(name) }
                            }
                            expenseCategory = ""
                        } catch { store.report(error) }
                    }.buttonStyle(.borderless).accessibilityIdentifier("expense-category-add")
                }
            }
            Section(L("travel")) {
                Picker(L("trip"), selection: $show.trip) {
                    Text(L("unset")).tag(UUID?.none)
                    ForEach(store.archive.trips) { Text($0.name).tag(Optional($0.id)) }
                }.accessibilityIdentifier("show-trip")
                Field(key: "weather", text: $show.weather)
                DecimalField(key: "temperature", value: Binding(
                    get: { show.temperature.flatMap { $0.isFinite ? Decimal($0) : nil } },
                    set: { show.temperature = $0.map { NSDecimalNumber(decimal: $0).doubleValue } }
                ))
            }
            Section(L("reminder")) {
                Toggle(L("reminder.custom"), isOn: $reminder).accessibilityIdentifier("show-reminder")
                if reminder { DatePicker(L("reminder"), selection: $reminderDate).accessibilityIdentifier("show-reminder-time") }
                Toggle(L("anniversary"), isOn: $show.anniversary).accessibilityIdentifier("show-anniversary")
            }
            Section(L("work.palette")) {
                let choices = show.color.isEmpty || Theme.colors.contains(show.color) ? Theme.colors : Theme.colors + [show.color]
                Picker(L("work.palette"), selection: $show.color) {
                    Text(L("default")).tag("")
                    ForEach(choices, id: \.self) { value in
                        Label(value, systemImage: "circle.fill").foregroundStyle(Color(hex: value)).tag(value)
                    }
                }.accessibilityIdentifier("show-palette")
                Field(key: "color.hex", text: $searchColor)
                Button(L("apply")) {
                    let value = searchColor.replacingOccurrences(of: "#", with: "").uppercased()
                    guard value.count == 6, UInt32(value, radix: 16) != nil else { store.issue = "error.invalid"; return }
                    show.color = value
                    changeColor = true
                }.accessibilityIdentifier("show-custom-color")
            }
            if store.archive.shows.contains(where: { $0.id == show.id }) {
                Button(L("delete"), role: .destructive) {
                    do {
                        try store.modify { next in
                            next.shows.removeAll { $0.id == self.show.id }
                            for index in next.entries.indices where next.entries[index].plannedID == self.show.id {
                                next.entries[index].plannedID = nil
                            }
                        }
                        route.panel = nil
                        _ = route.path.popLast()
                    } catch { store.report(error) }
                }.accessibilityIdentifier("show-delete")
            }
        }
        .environment(\.editMode, $editing)
        .modifier(PanelToolbar(title: "edit.show"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("save")) { save() }.accessibilityIdentifier("show-save")
            }
        }
        .alert(L("error.duplicate"), isPresented: $duplicate) {
            Button(L("keep.both")) { save(force: true) }.accessibilityIdentifier("duplicate-keep")
            Button(L("cancel"), role: .cancel) {}.accessibilityIdentifier("duplicate-cancel")
        }
        .onAppear {
            guard !started else { return }
            started = true
            day = show.day.text
            artist = show.artists.joined(separator: ", ")
            tags = show.tags.joined(separator: ", ")
            searchColor = show.color
            changeColor = restoreColorChange
            reminder = show.reminder != nil
            reminderDate = show.reminder ?? .now.addingTimeInterval(86400)
        }
    }

    private var templates: some View {
        let works = store.archive.library.filter { [.ticket, .template, .palette, .category].contains($0.kind) }
        return Menu(L("library")) {
            ForEach(works) { work in
                Button(work.name) {
                    do {
                        try work.apply(to: &show)
                        artist = show.artists.joined(separator: ", ")
                        changeColor = false
                    } catch { store.report(error) }
                }.accessibilityIdentifier("apply-work-\(work.id)")
            }
            Button(L("work.template.save")) {
                var source = show
                source.artists = words(artist)
                if let date = try? LocalDay(day) { source.day = date }
                let work = Work(kind: .template, name: source.title, template: PublicShow(source, songs: true),
                                tour: source.tour, defaultExpenses: source.expenses.map(\.category))
                route.present(.work(work, false))
            }.accessibilityIdentifier("template-from-show")
        }.accessibilityIdentifier("show-library")
    }

    private var seat: some View {
        Section(L("seat")) {
            Field(key: "seat.area", text: $show.seatArea)
            Field(key: "seat.floor", text: $show.seatFloor)
            Field(key: "seat.row", text: $show.seatRow)
            Field(key: "seat.number", text: $show.seatNumber)
            Field(key: "seat.view", text: $show.seatView)
        }
    }

    private var songSection: some View {
        Section(L("setlist")) {
            ForEach($show.songs) { $song in
                DisclosureGroup(optional(song.title)) {
                    Field(key: "song.title", text: $song.title)
                    Field(key: "song.stage", text: $song.stage)
                    Field(key: "artists", text: $song.artist)
                    Picker(L("category"), selection: $song.kind) {
                        ForEach(Song.kinds, id: \.self) { Text(L("song." + $0)).tag($0) }
                    }.accessibilityIdentifier("song-kind-\(song.id)")
                    Toggle(L("song.first"), isOn: $song.first).accessibilityIdentifier("song-first-\(song.id)")
                }.accessibilityIdentifier("song-\(song.id)")
            }.onMove { show.songs.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { show.songs.remove(atOffsets: $0) }
            Button(L("reorder")) { editing = editing == .active ? .inactive : .active }.accessibilityIdentifier("song-reorder")
            Button(L("add.song")) { show.songs.append(Song()) }.accessibilityIdentifier("song-add")
            Field(key: "song.paste", text: $copiedSet)
            Button(L("song.apply")) {
                show.songs += copiedSet.split(whereSeparator: \.isNewline).map { Song(title: String($0)) }
                copiedSet = ""
            }.accessibilityIdentifier("song-paste")
            Menu(L("song.tour")) {
                ForEach(store.archive.shows.filter { !$0.songs.isEmpty && $0.id != show.id }) { previous in
                    Button(previous.title) { show.songs += previous.songs.map { song in var item = song; item.id = UUID(); return item } }
                        .accessibilityIdentifier("song-copy-\(previous.id)")
                }
            }.accessibilityIdentifier("song-tour")
        }
    }

    private func suggestions(_ input: String, values: [String], id: String,
                             select: @escaping (String) -> Void) -> some View {
        let key = input.split(separator: ",", omittingEmptySubsequences: false).last
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let list = Set(values.filter { !$0.isEmpty && $0 != key && (key.isEmpty || $0.localizedCaseInsensitiveContains(key)) })
        return ForEach(Array(list.sorted().prefix(3)), id: \.self) { value in
            Button(value) { select(value) }.accessibilityIdentifier("suggest-\(id)-\(value)")
        }
    }

    private func words(_ text: String) -> [String] {
        text.split(whereSeparator: { ",、，".contains($0) }).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func save(force: Bool = false) {
        var value = show
        do {
            value.day = try LocalDay(day)
            value.artists = words(artist)
            value.tags = words(tags)
            value.reminder = reminder ? reminderDate : nil
            guard value.temperature?.isFinite != false else { throw LogError.invalid }
            if changeColor && !store.archive.access.allows(.customColor, pro: purchase.pro) { throw LogError.locked }
            try store.save(value, allowDuplicate: force, customColor: changeColor && !purchase.pro)
            if reminder || value.anniversary { Task { await ReminderCenter.permission(); store.reconcileReminders() } }
            route.panel = nil
            if push { route.show(.show(value.id)) }
        } catch LogError.duplicate { duplicate = true }
        catch LogError.locked { route.upgrade(returnTo: .show(value, push, customColor: changeColor)) }
        catch { store.report(error) }
    }
}

struct ExpenseEditor: View {
    @Binding var expenses: [Expense]
    let categories: [String]
    var body: some View {
        ForEach($expenses) { $expense in
            DisclosureGroup(expenseName(expense.category) + " · " + optional(expense.share.map {
                $0.isNaN ? "" : money([expense.currency: $0])
            } ?? "")) {
                Picker(L("category"), selection: $expense.category) {
                    ForEach(Array(Set(Expense.categories + categories + [expense.category])).sorted(), id: \.self) {
                        Text(expenseName($0)).tag($0)
                    }
                }.accessibilityIdentifier("expense-kind-\(expense.id)")
                DecimalField(key: "amount", value: $expense.amount)
                Field(key: "currency", text: $expense.currency).textInputAutocapitalization(.characters)
                Stepper(fmt("split", expense.people), value: $expense.people, in: 1...100)
                    .accessibilityIdentifier("expense-split-\(expense.id)")
                Button(L("delete"), role: .destructive) {
                    let id = expense.id
                    expenses.removeAll { $0.id == id }
                }.accessibilityIdentifier("expense-delete-\(expense.id)")
            }.accessibilityIdentifier("expense-\(expense.id)")
        }
        Button(L("add.expense")) { expenses.append(Expense()) }.accessibilityIdentifier("expense-add")
    }
}

struct EntryEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State var entry: Entry
    @State private var day = ""
    @State private var times: [String: String] = [:]
    @State private var started = false

    var body: some View {
        Form {
            Section(L("detail")) {
                Field(key: "title", text: $entry.show.title)
                DateFields(day: $day, time: $entry.show.time, zone: $entry.show.zone)
                Picker(L("category"), selection: $entry.show.category) {
                    ForEach(Show.categories, id: \.self) { Text(categoryName($0)).tag($0) }
                }.accessibilityIdentifier("entry-category")
                if !entry.show.isStream { Field(key: "venue", text: $entry.show.venue) }
                Field(key: "batch.name", text: $entry.batch)
                Field(key: "link", text: $entry.link).keyboardType(.URL)
                Field(key: "notes", text: $entry.notes)
                Stepper(fmt("tickets", entry.quantity), value: $entry.quantity, in: 1...100).accessibilityIdentifier("entry-quantity")
                DecimalField(key: "amount", value: $entry.price)
                Field(key: "currency", text: $entry.currency).textInputAutocapitalization(.characters)
            }
            Section(L("reminder")) {
                ForEach(["apply", "result", "deadline"], id: \.self) { key in
                    Field(key: "date." + key, text: Binding(get: { times[key] ?? "" }, set: { times[key] = $0 }))
                        .keyboardType(.numbersAndPunctuation)
                }
                Toggle(L("notifications"), isOn: $entry.reminders).accessibilityIdentifier("entry-notification")
            }
            if let saved = store.archive.entries.first(where: { $0.id == entry.id }) {
                Section(L("status")) {
                    Text(L("lottery." + saved.status.rawValue))
                    ForEach(saved.status.next, id: \.self) { status in
                        Button(L("lottery." + status.rawValue)) { save(status) }
                            .accessibilityIdentifier("entry-to-\(status.rawValue)")
                    }
                    if saved.status == .won {
                        Button(L("plan.create")) { save(nil, link: true) }.accessibilityIdentifier("editor-create-plan")
                    }
                }
            }
        }
        .modifier(PanelToolbar(title: "lottery"))
        .toolbar { ToolbarItem(placement: .confirmationAction) {
            Button(L("save")) { save() }.accessibilityIdentifier("entry-save")
        } }
        .onAppear {
            guard !started else { return }
            started = true
            day = entry.show.day.text
            for (key, date) in [("apply", entry.application), ("result", entry.result), ("deadline", entry.deadline)] {
                if let date {
                    let format = DateFormatter()
                    format.locale = Locale(identifier: "en_US_POSIX")
                    format.timeZone = TimeZone(identifier: entry.show.zone)
                    format.dateFormat = "yyyy-MM-dd HH:mm"
                    times[key] = format.string(from: date)
                }
            }
        }
    }

    private func save(_ status: LotteryStatus? = nil, link: Bool = false) {
        do {
            var value = entry
            value.show.day = try LocalDay(day)
            value.show.link = value.link
            value.application = try instant("apply")
            value.result = try instant("result")
            value.deadline = try instant("deadline")
            try store.saveEntry(value, transition: status, link: link)
            if value.reminders && (value.application != nil || value.result != nil || value.deadline != nil) {
                Task { await ReminderCenter.permission(); store.reconcileReminders() }
            }
            route.panel = nil
        } catch { store.report(error) }
    }

    private func instant(_ key: String) throws -> Date? {
        let raw = times[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let parts = raw.split(separator: " ")
        guard parts.count == 2 else { throw LogError.date }
        return try LocalDay(String(parts[0])).instant(time: String(parts[1]), zone: entry.show.zone)
    }
}

struct BatchEntries: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @State private var rows: [Entry] = []
    @State private var rejected: [Int] = []

    var body: some View {
        Form {
            Text(L("batch.help")).minor()
            TextEditor(text: $text).frame(minHeight: 120).accessibilityIdentifier("batch-text")
            PhotosPicker(selection: $photo, matching: .images) { Text(L("ocr")) }.accessibilityIdentifier("batch-ocr")
            Button(L("preview")) { preview() }.accessibilityIdentifier("batch-preview")
            ForEach($rows) { $entry in
                HStack {
                    Text(entry.show.day.text).minor()
                    Field(key: "title", text: $entry.show.title)
                }
            }
            if !rejected.isEmpty { Text(fmt("csv.errors", rejected.map(String.init).joined(separator: ", "))) }
            Button(L("save")) {
                do {
                    guard rows.allSatisfy({ !$0.show.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                        throw LogError.invalid
                    }
                    try store.modify { $0.entries += self.rows }
                    route.panel = nil
                } catch { store.report(error) }
            }.disabled(rows.isEmpty).accessibilityIdentifier("batch-save")
        }.modifier(PanelToolbar(title: "batch"))
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw LogError.media }
                        text = try await MediaTools.text(data)
                    } catch { store.report(error) }
                }
            }
    }

    private func preview() {
        rows = []
        rejected = []
        for (index, line) in text.split(whereSeparator: \.isNewline).enumerated() {
            let f = line.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
            if f.count >= 2, let day = try? LocalDay(String(f[0])), !f[1].isEmpty {
                rows.append(Entry(show: Show(title: String(f[1]), day: day, venue: f.count == 3 ? String(f[2]) : "")))
            } else { rejected.append(index + 1) }
        }
    }
}
