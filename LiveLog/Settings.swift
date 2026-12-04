
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var purchase: Purchases
    @Environment(\.openURL) private var open
    @State private var backupDocument: BackupDocument?
    @State private var exportingBackup = false
    private let email = "2522855586@qq.com"

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Header(title: "settings") { EmptyView() }
            row("library", "square.stack", "settings-library") { route.show(.library) }
            row("backup.save", "externaldrive", "settings-backup") {
                do {
                    backupDocument = BackupDocument(data: try store.backup())
                    exportingBackup = true
                } catch { store.report(error) }
            }
            row("backup.restore", "arrow.clockwise", "settings-restore-backup") { route.present(.backup) }
            row("import", "qrcode.viewfinder", "settings-import") { route.present(.receive) }
            row("csv.import", "tablecells", "settings-csv-import") { route.present(.csv) }
            row("csv.export", "tablecells.badge.ellipsis", "settings-csv-export") { export(.csv) }
            row("pdf.export", "doc.richtext", "settings-pdf-export") { export(.pdf) }
            row("wishes", "heart", "settings-wishes") { route.show(.wishes) }
            Toggle(L("notifications"), isOn: Binding(
                get: { store.archive.notifications },
                set: { enabled in
                    do {
                        try store.modify { $0.notifications = enabled }
                        if enabled { Task { await ReminderCenter.permission(); store.reconcileReminders() } }
                    } catch { store.report(error) }
                }
            )).accessibilityIdentifier("settings-notifications").card()
            Toggle(L("theme.dark"), isOn: Binding(
                get: { store.archive.dark },
                set: { value in
                    do {
                        if value {
                            try store.feature(.theme, pro: purchase.pro) { $0.dark = true }
                        } else { try store.modify { $0.dark = false } }
                    } catch LogError.locked { route.present(.paywall) }
                    catch { store.report(error) }
                }
            )).accessibilityIdentifier("settings-theme").card()
            row("premium", "ticket", "settings-upgrade") { route.present(.paywall) }
            row("purchase.restore", "arrow.counterclockwise", "settings-purchase-restore") {
                Task {
                    await purchase.restore()
                    if let issue = purchase.issue { store.issue = issue; purchase.issue = nil }
                }
            }
            row("privacy", "hand.raised", "settings-privacy") { route.show(.privacy) }
            LineButton(title: L("contact"), sub: L("contact.note") + email, icon: "envelope", id: "settings-contact") {
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                if let url = URL(string: "mailto:\(email)?subject=Live%20Log%20\(version)%20Feedback") {
                    open(url) { accepted in
                        if !accepted { UIPasteboard.general.string = self.email; self.store.issue = "contact.copied" }
                    }
                }
            }
        }.screen().navigationBarTitleDisplayMode(.inline)
            .fileExporter(isPresented: $exportingBackup, document: backupDocument, contentType: .liveLogBackup,
                          defaultFilename: "LiveLog-" + LocalDay.today(in: TimeZone.current.identifier).text) { result in
                if case .failure(let error) = result { store.report(error) }
                backupDocument = nil
            }
    }

    private func row(_ title: String, _ icon: String, _ id: String, action: @escaping () -> Void) -> some View {
        LineButton(title: L(title), icon: icon, id: id, run: action)
    }

    private func export(_ feature: Premium) {
        do {
            let file = try store.feature(feature, pro: purchase.pro) { archive in
                let shows = archive.shows.sorted { $0.day < $1.day }
                let format = feature.rawValue
                let data = feature == .csv ? try CSV.encode(shows) : Self.pdf(shows, archive: archive)
                return try CardShare.file(data, "LiveLog", ext: format)
            }
            route.present(.share([file]))
        } catch LogError.locked { route.present(.paywall) }
        catch { store.report(error) }
    }

    private static func pdf(_ shows: [Show], archive: Archive) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let font = UIFont.systemFont(ofSize: 12)
        return renderer.pdfData { context in
            context.beginPage()
            (L("app") as NSString).draw(at: CGPoint(x: 36, y: 35), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)])
            var y: CGFloat = 78
            for show in shows {
                let parts = [show.day.text, show.title, show.venue, show.artists.joined(separator: " / "),
                             show.seat, show.companions, money(archive.totals([show]))].filter { !$0.isEmpty }
                let line = parts.joined(separator: " · ") as NSString
                let height = min(700, ceil(line.boundingRect(with: CGSize(width: 523, height: 700),
                                                options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height))
                if y + height > 806 { context.beginPage(); y = 36 }
                line.draw(in: CGRect(x: 36, y: y, width: 523, height: height + 2), withAttributes: [.font: font])
                y += height + 11
            }
        }
    }
}

struct Paywall: View {
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var purchase: Purchases

    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Spacer()
                IconAction(title: "close", icon: "xmark", id: "paywall-close") { route.finishPaywall() }
            }
            Illustration(id: 2).frame(width: 125, height: 125)
            Text(L("premium")).font(.title2.bold())
            Text(L("purchase.free")).minor()
            VStack(alignment: .leading, spacing: 12) {
                ForEach(["purchase.media", "purchase.recap", "purchase.diy"], id: \.self) { key in
                    Label(L(key), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.blue)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).card(fill: Theme.tint)
            Action(title: purchase.owned ? "purchase.owned" : fmt("purchase.once", purchase.price),
                   icon: "ticket", id: "paywall-buy") { Task { await purchase.buy() } }
                .disabled(purchase.owned || purchase.busy)
            Button(L("purchase.restore")) { Task { await purchase.restore() } }
                .frame(minHeight: 44).disabled(purchase.busy).accessibilityIdentifier("paywall-restore")
            if let issue = purchase.issue { Text(L(issue)).minor() }
        }.padding(8).card().screen()
            .task { if !Launch.fixture { await purchase.load() } }
            .onDisappear { purchase.issue = nil }
            .onChange(of: purchase.owned) { _, owned in if owned { route.finishPaywall() } }
    }
}

struct ReceiveView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var text = ""
    @State private var imported: Imported?
    @State private var picked: PhotosPickerItem?
    @State private var filePicker = false
    @State private var collector = QRCollector()
    @State private var progress = ""
    @State private var issue = ""

    var body: some View {
        Form {
            Section(L("copy.code")) {
                TextEditor(text: $text).frame(minHeight: 115).accessibilityIdentifier("import-text")
                Button(L("preview")) { decode(text) }.accessibilityIdentifier("import-preview")
                PhotosPicker(selection: $picked, matching: .images) { Text(L("qr.photo")) }.accessibilityIdentifier("import-photo")
                Button(L("media.files")) { filePicker = true }.accessibilityIdentifier("import-file")
                if !progress.isEmpty {
                    Text(progress).minor()
                    Button(L("clear")) { collector = QRCollector(); progress = ""; issue = "" }.accessibilityIdentifier("import-reset")
                }
                if !issue.isEmpty { Text(L(issue)).minor().accessibilityIdentifier("import-error") }
            }
            if let imported {
                Section(L("preview")) {
                    switch imported {
                    case .show(let show):
                        Text([show.title, show.date.text, show.time, show.venue, show.zone,
                              show.artists.joined(separator: " · "), show.link ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
                            .accessibilityIdentifier("import-show-summary")
                        if let match = match(show) {
                            Text(L("error.duplicate")).minor()
                            Text([match.title, match.day.text, match.venue, match.artists.joined(separator: " · ")]
                                .filter { !$0.isEmpty }.joined(separator: "\n"))
                            Button(L("use.existing")) { route.panel = nil; route.show(.show(match.id)) }.accessibilityIdentifier("import-existing")
                            Button(L("merge.songs")) { merge(show, with: match) }.accessibilityIdentifier("import-merge")
                        }
                    case .work(let work):
                        workPoster(work)
                        if store.archive.library.contains(where: { $0.id == work.id || ($0.kind == work.kind && $0.name == work.name) }) {
                            Text(L("error.duplicate")).minor()
                            Button(L("use.existing")) { route.panel = nil }.accessibilityIdentifier("import-existing")
                        }
                    }
                    Button(L("import.save")) { save(imported) }.accessibilityIdentifier("import-save")
                }
            }
        }.modifier(PanelToolbar(title: "import"))
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw LogError.media }
                        try await scan(data)
                    } catch { issue = "error.media" }
                    picked = nil
                }
            }
            .fileImporter(isPresented: $filePicker, allowedContentTypes: [.image, .plainText, .liveLogWork]) { result in
                Task {
                    do {
                        let url = try result.get()
                        let data = try MediaTools.read(url, max: 20_000_000)
                        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { try await scan(data) }
                        else if let code = String(data: data, encoding: .utf8) { text = code; decode(code) }
                        else { throw LogError.invalid }
                    } catch { issue = "error.media" }
                }
            }
            .task {
                #if DEBUG
                if route.incomingURL == nil, text.isEmpty, let code = try? Seed.friendCode(in: store.archive) {
                    text = code
                }
                #endif
                if let url = route.incomingURL {
                    route.incomingURL = nil
                    do {
                        let data = try MediaTools.read(url, max: 20_000_000)
                        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { try await scan(data) }
                        else { text = String(decoding: data, as: UTF8.self); decode(text) }
                    } catch { issue = "error.media" }
                }
            }
    }

    private func scan(_ data: Data) async throws {
        let codes = try await MediaTools.codes(data).filter { $0.hasPrefix("LL|") || $0.hasPrefix("LLP|") }
        guard !codes.isEmpty else { throw LogError.invalid }
        for code in codes { decode(code) }
    }

    private func decode(_ input: String) {
        do {
            imported = try collector.accept(input)
            progress = imported == nil ? collector.progress : ""
            issue = ""
        } catch {
            imported = nil
            issue = (error as? LogError).map { "error." + $0.rawValue } ?? "error.invalid"
        }
    }

    private func match(_ show: PublicShow) -> Show? {
        guard let value = try? show.draft() else { return nil }
        return store.archive.shows.first { $0.matches(value) }
    }

    private func merge(_ show: PublicShow, with existing: Show) {
        var merged = existing
        var keys = Set(merged.songs.map { [$0.title, $0.stage, $0.artist, $0.kind].joined(separator: "|") })
        for song in show.songs ?? [] where keys.insert([song.title, song.stage, song.artist, song.kind].joined(separator: "|")).inserted {
            var copy = song
            copy.id = UUID()
            merged.songs.append(copy)
        }
        if merged.link.isEmpty { merged.link = show.link ?? "" }
        route.present(.show(merged, true))
    }

    private func save(_ imported: Imported) {
        do {
            switch imported {
            case .show(let show):
                route.present(.show(try show.draft(), true))
            case .work(var work):
                if let art = work.artwork { work.artwork = try MediaTools.transparentArtwork(art) }
                if store.archive.library.contains(where: { $0.id == work.id }) { work.id = UUID() }
                try store.modify { $0.library.append(work) }
                route.panel = nil
                route.show(.work(work.id))
            }
        } catch { issue = "error.invalid" }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.liveLogBackup] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LogError.media }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupImport: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var importer = false
    @State private var backup: Backup?
    @State private var replace = false
    @State private var issue = ""

    var body: some View {
        Form {
            Button(L("media.files")) { importer = true }.accessibilityIdentifier("backup-select")
            if !issue.isEmpty { Text(L(issue)).minor() }
            if let backup {
                Text(fmt("backup.preview", backup.archive.shows.count, backup.archive.entries.count,
                         backup.archive.library.count, backup.media.count))
                Button(L("backup.merge")) { restore(backup, merge: true) }.accessibilityIdentifier("backup-merge")
                Button(L("backup.replace"), role: .destructive) { replace = true }.accessibilityIdentifier("backup-replace")
            }
        }.modifier(PanelToolbar(title: "backup.restore"))
            .fileImporter(isPresented: $importer, allowedContentTypes: [.liveLogBackup]) { result in
                do { try load(result.get()) } catch { issue = "error.invalid"; backup = nil }
            }
            .task {
                if let url = route.incomingURL {
                    route.incomingURL = nil
                    do { try load(url) } catch { issue = "error.invalid"; backup = nil }
                }
            }
            .alert(L("backup.confirm"), isPresented: $replace) {
                Button(L("backup.replace"), role: .destructive) { if let backup { restore(backup, merge: false) } }
                    .accessibilityIdentifier("backup-confirm")
                Button(L("cancel"), role: .cancel) {}.accessibilityIdentifier("backup-cancel")
            }
    }

    private func load(_ url: URL) throws {
        let data = try MediaTools.read(url, max: Int.max)
        let value = try JSONDecoder().decode(Backup.self, from: data)
        _ = try value.validated()
        backup = value
        issue = ""
    }

    private func restore(_ backup: Backup, merge: Bool) {
        do { try store.restore(backup, merge: merge); route.panel = nil }
        catch { issue = "error.invalid" }
    }
}

struct CSVImport: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @State private var importer = false
    @State private var columns: [String] = []
    @State private var rows: [[String]] = []
    @State private var mapping: [String: Int] = [:]
    @State private var order = "ymd"
    @State private var zone = TimeZone.current.identifier
    @State private var preview: [Show] = []
    @State private var errors: [Int] = []
    @State private var duplicates = 0
    @State private var issue = ""
    @State private var correction = ""

    var body: some View {
        Form {
            Button(L("media.files")) { importer = true }.accessibilityIdentifier("csv-select")
            if !issue.isEmpty { Text(L(issue)).minor() }
            if !columns.isEmpty {
                Section(L("csv.mapping")) {
                    ForEach(CSV.headers, id: \.self) { key in
                        Picker(L("csv." + key), selection: Binding(
                            get: { mapping[key, default: -1] }, set: { mapping[key] = $0; preview = [] }
                        )) {
                            Text(L("unset")).tag(-1)
                            ForEach(columns.indices, id: \.self) { Text(columns[$0]).tag($0) }
                        }.accessibilityIdentifier("csv-column-\(key)")
                    }
                    Picker(L("date.order"), selection: $order) {
                        ForEach(["ymd", "mdy", "dmy"], id: \.self) { Text($0.uppercased()).tag($0) }
                    }.accessibilityIdentifier("csv-date-order")
                    Field(key: "timezone", text: $zone)
                    Button(L("preview")) { check() }.accessibilityIdentifier("csv-preview")
                }
            }
            if !errors.isEmpty {
                Section(fmt("csv.errors", errors.map(String.init).joined(separator: ", "))) {
                    Text(L("csv.correct")).minor()
                    TextEditor(text: $correction).frame(minHeight: 100).accessibilityIdentifier("csv-corrections")
                    Button(L("apply")) {
                        do {
                            let corrected = try CSV.rows(correction)
                            guard corrected.count == errors.count else { throw LogError.invalid }
                            for (line, row) in zip(errors, corrected) { rows[line - 2] = row }
                            check()
                        } catch { issue = "error.invalid" }
                    }.accessibilityIdentifier("csv-correct-apply")
                }
            }
            if duplicates > 0 { Text(fmt("csv.duplicates", duplicates)).minor() }
            ForEach(preview) { Text($0.day.text + " · " + $0.title + " · " + $0.zone) }
            if !preview.isEmpty {
                Button(fmt("csv.commit", preview.count)) {
                    do {
                        try store.modify { next in
                            for show in self.preview where !next.shows.contains(where: { $0.matches(show) }) { next.shows.append(show) }
                            next.updateMilestones()
                        }
                        route.panel = nil
                    } catch { issue = "error.invalid" }
                }.accessibilityIdentifier("csv-commit")
            }
        }.modifier(PanelToolbar(title: "csv.import"))
            .fileImporter(isPresented: $importer, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                do {
                    let data = try MediaTools.read(result.get(), max: 30_000_000)
                    guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) else { throw LogError.invalid }
                    let all = try CSV.rows(text)
                    guard let first = all.first else { throw LogError.invalid }
                    columns = first
                    rows = Array(all.dropFirst())
                    mapping = [:]
                    for key in CSV.headers { mapping[key] = first.firstIndex { $0.lowercased() == key || $0 == L("csv." + key) } }
                    preview = []; errors = []; duplicates = 0; issue = ""
                } catch { issue = "error.invalid" }
            }
    }

    private func check() {
        preview = []; errors = []; duplicates = 0; issue = ""
        for (offset, row) in rows.enumerated() {
            do {
                let show = try CSV.show(row, mapping: mapping, zone: zone, order: order)
                if (store.archive.shows + preview).contains(where: { $0.matches(show) }) { duplicates += 1 }
                else { preview.append(show) }
            } catch { errors.append(offset + 2) }
        }
        correction = errors.map { line in
            rows[line - 2].map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",")
        }.joined(separator: "\n")
    }
}
