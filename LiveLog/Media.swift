
import SwiftUI
import PhotosUI
import Photos
import Vision
import CoreImage.CIFilterBuiltins
import AVKit
import UniformTypeIdentifiers
import UIKit

enum MediaTools {
    static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil else { return nil }
        return url
    }

    static func jpeg(_ image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, 3600 / max(size.width, size.height))
        let output = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: output, format: format).jpegData(withCompressionQuality: 0.88) { _ in
            image.draw(in: CGRect(origin: .zero, size: output))
        }
    }

    static func transparentArtwork(_ data: Data) throws -> Data {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { throw LogError.media }
        let factor = min(1, 512 / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * factor), height: max(1, image.size.height * factor))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func transformed(_ image: UIImage, rotate: Bool) -> Data? {
        let w = image.size.width
        let h = image.size.height
        let output = rotate ? CGSize(width: h, height: w) : CGSize(width: w * 0.8, height: h * 0.8)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: output, format: format).jpegData(withCompressionQuality: 0.9) { context in
            if rotate {
                context.cgContext.translateBy(x: h, y: 0)
                context.cgContext.rotate(by: .pi / 2)
                image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            } else {
                image.draw(in: CGRect(x: -w * 0.1, y: -h * 0.1, width: w, height: h))
            }
        }
    }

    static func read(_ url: URL, max: Int = 300_000_000) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > max { throw LogError.length }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= max else { throw LogError.length }
        return data
    }

    static func text(_ data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ja-JP", "en-US", "zh-Hans", "zh-Hant"]
            try VNImageRequestHandler(data: data).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }

    static func codes(_ data: Data) async throws -> [String] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(data: data).perform([request])
            return (request.results ?? []).compactMap(\.payloadStringValue)
        }.value
    }

    static func qr(_ value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        let context = CIContext()
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 5, y: 5)),
              let cg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct SeatMap: View {
    let pin: SeatPin?
    var photo: UIImage?
    var diagram: UIImage?
    var map = "arena"
    var editing: ((Double, Double) -> Void)?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let image = photo ?? diagram
            let aspect = image.map { $0.size.width / max(1, $0.size.height) } ?? size.width / max(1, size.height)
            let w = min(size.width, size.height * aspect)
            let h = min(size.height, size.width / max(0.01, aspect))
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Theme.tint)
                if let image { Image(uiImage: image).resizable().scaledToFit() }
                else { blocks }
                if let pin {
                    Image(systemName: "mappin.circle.fill").font(.title3)
                        .foregroundStyle(Theme.blue, Theme.yellow)
                        .position(x: size.width / 2 + (pin.x - 0.5) * w,
                                  y: size.height / 2 + (pin.y - 0.5) * h)
                }
            }.clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { p in
                    guard w > 0, h > 0 else { return }
                    let x = (p.x - (size.width - w) / 2) / w
                    let y = (p.y - (size.height - h) / 2) / h
                    if (0...1).contains(x), (0...1).contains(y) { editing?(x, y) }
                }
        }
        .accessibilityLabel(L("seat.map"))
        .accessibilityIdentifier("pin-map")
    }

    private var blocks: some View {
        VStack(spacing: 5) {
            Capsule().fill(Theme.blue).frame(width: map == "hall" ? 45 : 65, height: 5)
            ForEach(0..<(map == "stadium" ? 3 : 2), id: \.self) { _ in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3).fill(Theme.blue.opacity(0.22)).frame(width: 19, height: 11)
                    }
                }
            }
        }.padding(5)
    }
}

struct PinEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var purchase: Purchases
    @EnvironmentObject private var route: Router
    let id: UUID
    var draft: SeatPin?
    @State private var pin: SeatPin?
    @State private var previous: SeatPin?
    @State private var base = "arena"
    @State private var photo: UUID?
    @State private var diagram: UUID?

    private var show: Show? { store.archive.shows.first { $0.id == id } }
    private var diagrams: [Work] { store.archive.library.filter { $0.kind == .diagram } }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Picker(L("seat.map"), selection: $base) {
                ForEach(["arena", "hall", "stadium"], id: \.self) { Text(L("map." + $0)).tag($0) }
            }.pickerStyle(.segmented).accessibilityIdentifier("pin-base")
            Picker(L("photo"), selection: $photo) {
                Text(L("unset")).tag(UUID?.none)
                ForEach(show?.photos ?? []) { item in Text(optional(item.caption.isEmpty ? L("media." + item.tag) : item.caption)).tag(Optional(item.id)) }
            }.accessibilityIdentifier("pin-photo")
            if !diagrams.isEmpty {
                Picker(L("work.diagram"), selection: $diagram) {
                    Text(L("unset")).tag(UUID?.none)
                    ForEach(diagrams) { work in Text(work.name).tag(Optional(work.id)) }
                }.accessibilityIdentifier("pin-diagram")
            }
            SeatMap(pin: pin, photo: store.image(show?.photos.first { $0.id == photo }),
                    diagram: diagrams.first { $0.id == diagram }?.artwork.flatMap { UIImage(data: $0) }, map: base) { x, y in
                previous = pin
                pin = SeatPin(x: x, y: y, photo: photo, map: base, diagram: diagram)
            }.frame(height: 245)
            if let value = pin {
                Slider(value: Binding(get: { value.x }, set: { pin?.x = $0 }), in: 0...1) { Text(L("pin.horizontal")) }
                    .accessibilityIdentifier("pin-horizontal")
                Slider(value: Binding(get: { value.y }, set: { pin?.y = $0 }), in: 0...1) { Text(L("pin.vertical")) }
                    .accessibilityIdentifier("pin-vertical")
            } else {
                Button(L("pin.center")) { pin = SeatPin(x: 0.5, y: 0.5, photo: photo, map: base, diagram: diagram) }
                    .accessibilityIdentifier("pin-place")
            }
            HStack {
                Action(title: "undo", icon: "arrow.uturn.backward", id: "pin-undo", primary: false) { pin = previous }
                Action(title: "clear", icon: "eraser", id: "pin-clear", primary: false) { previous = pin; pin = nil }
            }
            Action(title: "save", icon: "checkmark", id: "pin-save") { save() }
        }.screen().modifier(PanelToolbar(title: "seat.pin"))
            .onAppear { pin = draft ?? show?.pin; photo = pin?.photo; diagram = pin?.diagram; base = pin?.map ?? "arena" }
            .onChange(of: photo) { _, value in pin?.photo = value }
            .onChange(of: diagram) { _, value in pin?.diagram = value }
            .onChange(of: base) { _, value in pin?.map = value }
    }

    private func save() {
        do {
            let edit: (inout Archive) throws -> Void = { next in
                guard let index = next.shows.firstIndex(where: { $0.id == self.id }) else { throw LogError.invalid }
                next.shows[index].pin = self.pin
                next.shows[index].generated = false
            }
            if show?.pin == nil && pin != nil { try store.feature(.pin, pro: purchase.pro, edit) }
            else { try store.modify(edit) }
            route.panel = nil
        } catch LogError.locked { route.upgrade(returnTo: .pin(id, draft: pin)) }
        catch { store.report(error) }
    }
}

struct MediaEditor: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    let id: UUID
    @State var item: Media
    @State private var recognized = ""
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if item.kind == .video, let player {
                VideoPlayer(player: player).frame(height: 260)
            } else if let image = store.image(item) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 330)
            }
            Picker(L("media.tag"), selection: $item.tag) {
                ForEach(Media.tags, id: \.self) { Text(L("media." + $0)).tag($0) }
            }.accessibilityIdentifier("media-tag")
            TextField(L("media.caption"), text: $item.caption).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("media-caption")
            Action(title: "save", icon: "checkmark", id: "media-save") { update("metadata") }
            if item.kind == .photo {
                Button(L("media.cover")) { update("cover") }.accessibilityIdentifier("media-cover")
                Button(L("media.rotate")) { transform(true) }.accessibilityIdentifier("media-rotate")
                Button(L("media.crop")) { transform(false) }.accessibilityIdentifier("media-crop")
                Button(L("ocr")) {
                    Task {
                        do { recognized = try await MediaTools.text(MediaTools.read(store.url(item))) }
                        catch { store.report(error) }
                    }
                }.accessibilityIdentifier("media-ocr")
                if !recognized.isEmpty {
                    TextEditor(text: $recognized).frame(minHeight: 100).accessibilityIdentifier("ocr-text")
                    Button(L("copy")) { UIPasteboard.general.string = recognized }.accessibilityIdentifier("ocr-copy")
                    Button(L("song.apply")) {
                        do {
                            try store.modify { next in
                                guard let i = next.shows.firstIndex(where: { $0.id == self.id }) else { throw LogError.invalid }
                                next.shows[i].songs += self.recognized.split(whereSeparator: \.isNewline).map { Song(title: String($0)) }
                            }
                            route.panel = nil
                        } catch { store.report(error) }
                    }.accessibilityIdentifier("ocr-apply-songs")
                }
            }
            Button(L("media.up")) { update("up") }.accessibilityIdentifier("media-up")
            Button(L("delete"), role: .destructive) { update("remove") }.accessibilityIdentifier("media-delete")
        }.screen().modifier(PanelToolbar(title: "photo"))
            .task { if item.kind == .video { player = AVPlayer(url: store.url(item)) } }
    }

    private func update(_ action: String) {
        do { try store.editMedia(item, in: id, action: action); route.panel = nil }
        catch { store.report(error) }
    }

    private func transform(_ rotate: Bool) {
        do {
            guard let image = store.image(item), let data = MediaTools.transformed(image, rotate: rotate) else { throw LogError.media }
            try store.editMedia(item, in: id, action: rotate ? "rotate" : "crop", replacement: data)
            route.panel = nil
        } catch { store.report(error) }
    }
}
