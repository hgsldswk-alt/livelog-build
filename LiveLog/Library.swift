
import SwiftUI
import PhotosUI
import PencilKit
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Header(title: "library") {
                IconAction(title: "import", icon: "square.and.arrow.down", id: "library-import") { route.present(.receive) }
            }
            ForEach(WorkKind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L("work." + kind.rawValue)).font(.headline)
                        Spacer()
                        if kind == .layout {
                            Menu {
                                ForEach(["annual", "single", "milestone"], id: \.self) { scope in
                                    Button(L("scope." + scope)) { create(kind, scope: scope) }
                                        .accessibilityIdentifier("new-layout-\(scope)")
                                }
                            } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .accessibilityLabel(L("add")).accessibilityIdentifier("library-add-layout")
                        } else {
                            Button { create(kind) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .accessibilityLabel(L("add")).accessibilityIdentifier("library-add-\(kind.rawValue)")
                        }
                    }
                    ForEach(store.archive.library.filter { $0.kind == kind }) { work in
                        LineButton(title: work.name, icon: "square.stack", id: "library-work-\(work.id)") {
                            route.show(.work(work.id))
                        }
                    }
                }.card()
            }
        }.screen().navigationTitle(L("library")).navigationBarTitleDisplayMode(.inline)
    }
    private func create(_ kind: WorkKind, scope: String = "annual") {
        let show = kind == .template ? PublicShow(Show(title: ""), songs: true) : nil
        route.present(.work(Work(kind: kind, scope: scope, template: show), false))
    }
}

func workPoster(_ work: Work, export: Bool = false) -> Poster {
    let details = work.kind == .template ? work.template.map {
        [$0.artists.joined(separator: " / "), $0.venue, $0.songs?.map(\.title).joined(separator: " · ") ?? ""]
    } ?? [] : []
    var lines = details.enumerated().filter { !$0.element.isEmpty }.map {
        PosterLine(id: String($0.offset), title: "", value: $0.element)
    }
    if work.kind == .layout && work.scope == "annual" {
        let values = ["venues": fmt("venues.value", 5), "topVenue": L("seed.venue"),
                      "distance": "1,240 km", "expenses": money(["JPY": 186400])]
        lines = work.modules.compactMap { key in
            values[key].map { PosterLine(id: key, title: L("module." + key), value: $0) }
        }
    } else if work.kind == .ticket {
        lines = [PosterLine(id: "show", title: L("seed.next"), value: "2026-12-12 · " + L("seed.venue"))]
    }
    let symbol = ["star": "star.fill", "heart": "heart.fill", "music": "music.note"][work.sticker]
    return Poster(title: work.name, eyebrow: L("work." + work.kind.rawValue), lines: lines, style: work.layout,
                  color: work.color, pattern: work.pattern, sticker: work.artwork.flatMap { UIImage(data: $0) },
                  symbol: symbol, commemorative: work.kind == .ticket, expanded: export, exportHeight: 450)
}

struct WorkDetail: View {
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var store: LogStore
    let id: UUID
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let work = store.archive.library.first(where: { $0.id == id }) {
                workPoster(work)
                if let data = work.artwork, let image = UIImage(data: data), [.diagram, .sticker].contains(work.kind) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 250)
                }
                Action(title: "send", icon: "square.and.arrow.up", id: "work-send") { route.present(.send(.work(work))) }
                Action(title: "edit", icon: "square.and.pencil", id: "work-edit", primary: false) {
                    route.present(.work(work, true))
                }
                if work.kind == .template {
                    Action(title: "template.dates", icon: "calendar.badge.plus", id: "work-dates", primary: false) {
                        route.present(.templateDates(work))
                    }
                }
                if [.template, .ticket, .palette, .category].contains(work.kind) {
                    Action(title: "apply", icon: "checkmark", id: "work-apply", primary: false) {
                        do {
                            var show = Show()
                            try work.apply(to: &show)
                            route.present(.show(show, true))
                        } catch { store.report(error) }
                    }
                }
            }
        }.screen().navigationTitle(L("library")).navigationBarTitleDisplayMode(.inline)
    }
}

struct WorkEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var purchase: Purchases
    @EnvironmentObject private var route: Router
    @State var value: Work
    let editing: Bool
    @State private var photo: PhotosPickerItem?
    @State private var filePicker = false
    @State private var draw = false
    @State private var drawing = PKDrawing()
    @State private var songText = ""
    @State private var templateArtists = ""
    @State private var expensesText = ""

    var body: some View {
        Form {
            Section(L("work." + value.kind.rawValue)) {
                Field(key: "name", text: $value.name)
                if [.ticket, .layout, .palette, .sticker].contains(value.kind) {
                    Field(key: "color.hex", text: $value.color).textInputAutocapitalization(.characters)
                    Picker(L("work.palette"), selection: Binding(get: { value.color }, set: { value.color = $0 })) {
                        ForEach(Array(Set(Theme.colors + [value.color])).sorted(), id: \.self) { Text($0).tag($0) }
                    }.accessibilityIdentifier("work-color")
                }
                if value.kind == .layout || value.kind == .ticket {
                    Picker(L("style"), selection: $value.layout) {
                        ForEach(0..<6) { Text(L("style.\($0)")).tag($0) }
                    }.accessibilityIdentifier("work-style")
                    Picker(L("pattern"), selection: $value.pattern) {
                        ForEach(["none", "dots", "dash"], id: \.self) { Text(L("pattern." + $0)).tag($0) }
                    }.accessibilityIdentifier("work-pattern")
                    Picker(L("work.sticker"), selection: $value.sticker) {
                        ForEach(["none", "star", "heart", "music"], id: \.self) { Text(L("sticker." + $0)).tag($0) }
                    }.accessibilityIdentifier("work-sticker")
                    let stickers = store.archive.library.filter { $0.kind == .sticker && $0.artwork != nil }
                    if !stickers.isEmpty {
                        Menu(L("work.sticker")) {
                            ForEach(stickers) { item in
                                Button(item.name) { value.artwork = item.artwork }.accessibilityIdentifier("work-sticker-\(item.id)")
                            }
                        }.accessibilityIdentifier("work-imported-sticker")
                    }
                }
                if value.kind == .layout && value.scope == "annual" { modules }
                if value.kind == .template { template }
                if [.sticker, .diagram].contains(value.kind) { artwork }
            }
            workPoster(value)
        }.modifier(PanelToolbar(title: "library"))
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button(L("save")) { save() }.accessibilityIdentifier("work-save")
            } }
            .onAppear {
                songText = value.template?.songs?.map(\.title).joined(separator: "\n") ?? ""
                templateArtists = value.template?.artists.joined(separator: ", ") ?? ""
                expensesText = value.defaultExpenses.joined(separator: ", ")
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw LogError.media }
                        try setArt(data)
                    } catch { store.report(error) }
                }
            }
            .fileImporter(isPresented: $filePicker, allowedContentTypes: [.image]) { result in
                do { try setArt(MediaTools.read(result.get(), max: 20_000_000)) } catch { store.report(error) }
            }
    }

    private var template: some View {
        let keys: [(String, WritableKeyPath<PublicShow, String>)] = [
            ("title", \.title), ("venue", \.venue), ("time.input", \.time), ("timezone", \.zone)
        ]
        return Group {
            ForEach(keys.indices, id: \.self) { i in
                let (key, path) = keys[i]
                Field(key: key, text: Binding(
                    get: { value.template?[keyPath: path] ?? "" },
                    set: { value.template?[keyPath: path] = $0 }
                ))
            }
            Picker(L("category"), selection: Binding(
                get: { value.template?.category ?? "solo" }, set: { value.template?.category = $0 }
            )) {
                ForEach(Array(Set(Show.categories + [value.template?.category ?? "solo"])).sorted(), id: \.self) {
                    Text(categoryName($0)).tag($0)
                }
            }.accessibilityIdentifier("template-category")
            Field(key: "tour", text: $value.tour)
            Field(key: "artists", text: $templateArtists)
            Field(key: "expenses", text: $expensesText)
            TextEditor(text: $songText).frame(minHeight: 65).accessibilityIdentifier("template-songs")
        }
    }

    private var modules: some View {
        ForEach(["venues", "topVenue", "distance", "expenses"], id: \.self) { key in
            HStack {
                Toggle(L("module." + key), isOn: Binding(
                    get: { value.modules.contains(key) },
                    set: { enabled in
                        if enabled && !value.modules.contains(key) { value.modules.append(key) }
                        if !enabled { value.modules.removeAll { $0 == key } }
                    }
                )).accessibilityIdentifier("layout-module-\(key)")
                Button {
                    if let index = value.modules.firstIndex(of: key), index > 0 { value.modules.swapAt(index, index - 1) }
                } label: { Image(systemName: "arrow.up").frame(width: 40, height: 44) }
                    .buttonStyle(.borderless).accessibilityLabel(L("media.up")).accessibilityIdentifier("layout-up-\(key)")
            }
        }
    }

    private var artwork: some View {
        Group {
            PhotosPicker(selection: $photo, matching: .images) { Text(L("photo.add")) }.accessibilityIdentifier("work-photo")
            Button(L("media.files")) { filePicker = true }.accessibilityIdentifier("work-file")
            Button(L("draw")) { draw.toggle() }.accessibilityIdentifier("work-draw")
            if draw {
                DrawingView(drawing: $drawing).frame(height: 205).accessibilityIdentifier("work-canvas")
                Button(L("apply")) {
                    guard !drawing.bounds.isEmpty else { return }
                    let area = drawing.bounds.insetBy(dx: -8, dy: -8)
                    let scale = min(2, 512 / max(area.width, area.height))
                    value.artwork = drawing.image(from: area, scale: scale).pngData()
                    draw = false
                }.accessibilityIdentifier("work-drawing-apply")
            }
        }
    }

    private func setArt(_ data: Data) throws {
        value.artwork = try MediaTools.transparentArtwork(data)
    }

    private func save() {
        var work = value
        do {
            work.color = work.color.replacingOccurrences(of: "#", with: "").uppercased()
            if work.kind == .template {
                work.template?.artists = templateArtists.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                let original = value.template?.songs ?? []
                let titles = songText.split(whereSeparator: \.isNewline).map(String.init)
                work.template?.songs = original.map(\.title) == titles ? original : titles.map { Song(title: $0) }
                work.defaultExpenses = expensesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            }
            try work.validate()
            if editing {
                try store.modify { next in
                    guard let i = next.library.firstIndex(where: { $0.id == work.id }) else { throw LogError.invalid }
                    next.library[i] = work
                }
            } else {
                try store.feature(work.kind.feature, pro: purchase.pro) { $0.library.append(work) }
            }
            route.panel = nil
        } catch LogError.locked { route.upgrade(returnTo: .work(work, false)) }
        catch { store.report(error) }
    }
}

struct DrawingView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    func makeCoordinator() -> Coordinator { Coordinator(drawing: $drawing) }
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.tool = PKInkingTool(.pen, color: UIColor(Theme.blue), width: 5)
        return canvas
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {}
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let drawing: Binding<PKDrawing>
        init(drawing: Binding<PKDrawing>) { self.drawing = drawing }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { drawing.wrappedValue = canvasView.drawing }
    }
}

struct SendView: View {
    @EnvironmentObject private var route: Router
    @EnvironmentObject private var store: LogStore
    let value: Imported
    let source: UUID?
    @State private var link = false
    @State private var songs = false
    @State private var showQR = false
    @State private var codes: [String] = []

    private var outgoing: Imported {
        if case .show = value, let source,
           let source = store.archive.shows.first(where: { $0.id == source }) {
            return .show(PublicShow(source, link: link, songs: songs))
        }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            poster
            if case .show(let show) = outgoing {
                Text([show.title, show.artists.joined(separator: " · "), categoryName(show.category), show.date.text,
                      show.time, show.zone, show.venue, show.link ?? "", show.songs?.map(\.title).joined(separator: " · ") ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: "\n")).minor()
                Toggle(L("link"), isOn: $link).accessibilityIdentifier("send-link")
                Toggle(L("setlist"), isOn: $songs).accessibilityIdentifier("send-songs")
            }
            Text(L("transfer.notice")).minor()
            HStack {
                Action(title: "preview.image", icon: "photo", id: "send-image") { send(image: true) }
                Action(title: "import.file", icon: "doc", id: "send-file", primary: false) { send(image: false) }
            }
            if let code = try? Transfer.encode(outgoing) {
                if code.utf8.count <= Transfer.qrLimit {
                    Button(L("copy.code")) { UIPasteboard.general.string = code }.accessibilityIdentifier("send-copy")
                }
                if let set = try? Transfer.parts(code) {
                    Button(fmt("qr.count", set.count)) { codes = set; showQR.toggle() }.accessibilityIdentifier("send-qr")
                }
            }
            if showQR {
                ForEach(codes.indices, id: \.self) { i in
                    if let image = MediaTools.qr(codes[i]) {
                        VStack {
                            Text(L("import") + " \(i + 1)/\(codes.count)").font(.subheadline.bold())
                            Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                                .frame(maxHeight: 290).padding(10).background(.white)
                        }.frame(maxWidth: .infinity)
                    }
                }
                Action(title: "share", icon: "square.and.arrow.up", id: "send-qr-share", primary: false) {
                    do {
                        let files = try codes.enumerated().map { index, code in
                            let card = VStack {
                                Text(L("import") + " \(index + 1)/\(self.codes.count)").font(.headline)
                                if let image = MediaTools.qr(code) {
                                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 260, height: 260)
                                }
                            }.padding(16).background(.white).foregroundStyle(.black)
                            return try CardShare.file(CardShare.png(card), "\(self.value.title)-\(index + 1)", ext: "png")
                        }
                        route.present(.share(files.map { $0 as Any }))
                    } catch { store.report(error) }
                }
            }
        }.screen().modifier(PanelToolbar(title: "send"))
            .onChange(of: link) { _, _ in showQR = false }
            .onChange(of: songs) { _, _ in showQR = false }
    }

    private var poster: Poster { poster(export: false) }

    private func poster(export: Bool) -> Poster {
        switch outgoing {
        case .work(let work): return workPoster(work, export: export)
        case .show(let show):
            return Poster(title: show.title, eyebrow: [show.date.text, show.venue].filter { !$0.isEmpty }.joined(separator: " · "),
                          expanded: export, exportHeight: 450)
        }
    }

    private func send(image: Bool) {
        do {
            let file = image
                ? try CardShare.file(CardShare.png(poster(export: true).frame(width: 360)), value.title, ext: "png")
                : try CardShare.file(Data(Transfer.encode(outgoing).utf8), value.title, ext: "livelogwork")
            route.present(.share(image ? [file, CardShare.message] : [file]))
        } catch { store.report(error) }
    }
}
