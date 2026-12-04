
import SwiftUI
import StoreKit
import UserNotifications
import UniformTypeIdentifiers
import UIKit

extension UTType {
    static let liveLogBackup = UTType(exportedAs: "com.hgsldswk.livelog.backup")
    static let liveLogWork = UTType(exportedAs: "com.hgsldswk.livelog.work")
}

struct Backup: Codable {
    var version = 1
    var archive: Archive
    var media: [String: Data]

    func validated() throws -> Archive {
        guard version == 1, archive.schema == 1 else { throw LogError.version }
        var value = archive
        guard Set(value.shows.map(\.id)).count == value.shows.count,
              Set(value.entries.map(\.id)).count == value.entries.count,
              Set(value.library.map(\.id)).count == value.library.count,
              Set(value.trips.map(\.id)).count == value.trips.count else { throw LogError.duplicate }
        for i in value.shows.indices {
            try value.shows[i].normalize()
            let show = value.shows[i]
            guard Set(show.media.map(\.id)).count == show.media.count,
                  show.media.allSatisfy({ media[$0.file]?.isEmpty == false }),
                  show.photos.allSatisfy({ media[$0.file].flatMap { UIImage(data: $0) } != nil }),
                  show.pin?.photo.map({ id in show.photos.contains { $0.id == id } }) != false else {
                throw LogError.media
            }
        }
        let names = Set(value.shows.flatMap(\.media).map(\.file))
        guard Set(media.keys) == names else { throw LogError.media }
        for i in value.entries.indices {
            try value.entries[i].show.normalize()
            let entry = value.entries[i]
            guard entry.quantity > 0, Expense(currency: entry.currency, amount: entry.price).valid,
                  entry.plannedID.map({ id in value.shows.contains { $0.id == id } }) != false else {
                throw LogError.invalid
            }
        }
        guard value.trips.allSatisfy({ $0.expenses.allSatisfy(\.valid) && ($0.distance ?? 0) >= 0 }) else {
            throw LogError.invalid
        }
        for work in value.library { try work.validate() }
        return value
    }
}

@MainActor
final class LogStore: ObservableObject {
    @Published private(set) var archive = Archive()
    @Published var issue: String?
    @Published var payment: UUID?
    @Published var notice: Milestone?
    private let root: URL
    private let media: URL
    private var file: URL { root.appendingPathComponent("archive.json") }
    private var writable = true
    private var reminders: Task<Void, Never>?

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = Launch.fixture ? "LiveLog-Screens-\(UUID().uuidString)" : "LiveLog"
        root = base.appendingPathComponent(folder, isDirectory: true)
        media = root.appendingPathComponent("media", isDirectory: true)
        do {
            try fm.createDirectory(at: media, withIntermediateDirectories: true)
            if fm.fileExists(atPath: file.path) {
                archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
                guard archive.schema == 1 else { throw LogError.version }
            }
            if Launch.fixture { try Seed.populate(self) }
        } catch {
            writable = false
            report(error)
        }
    }

    func report(_ error: Error) {
        issue = (error as? LogError).map { "error." + $0.rawValue } ?? "error.invalid"
    }

    func commit(_ next: Archive, attachments: [String: Data] = [:]) throws {
        guard writable else { throw LogError.media }
        let fm = FileManager.default
        let bytes = try JSONEncoder().encode(next)
        var created: [URL] = []
        do {
            for (name, payload) in attachments {
                let url = media.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) {
                    guard try Data(contentsOf: url) == payload else { throw LogError.duplicate }
                } else {
                    try payload.write(to: url, options: [.atomic])
                    created.append(url)
                }
            }
            try bytes.write(to: file, options: [.atomic])
        } catch {
            for url in created { try? fm.removeItem(at: url) }
            throw error
        }
        let removed = Set(archive.shows.flatMap(\.media).map(\.file))
            .subtracting(next.shows.flatMap(\.media).map(\.file))
        archive = next
        for file in removed { try? fm.removeItem(at: media.appendingPathComponent(file)) }
        reconcileReminders()
    }

    func modify(_ body: (inout Archive) throws -> Void) throws {
        var next = archive
        try body(&next)
        try commit(next)
    }

    func save(_ original: Show, allowDuplicate: Bool = false, customColor: Bool = false) throws {
        var show = original
        show.title = show.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if show.title.isEmpty { show.title = L("untitled"); show.status = .draft }
        try show.normalize()
        var next = archive
        if !allowDuplicate && next.shows.contains(where: { $0.id != show.id && $0.matches(show) }) {
            throw LogError.duplicate
        }
        show.generated = false
        if let index = next.shows.firstIndex(where: { $0.id == show.id }) { next.shows[index] = show }
        else { next.shows.append(show) }
        if customColor { next.access.used.insert(.customColor) }
        next.savedShows += 1
        next.updateMilestones()
        let previous = Set(archive.milestones.map(\.id))
        try commit(next)
        notice = next.milestones.last { !previous.contains($0.id) }
    }

    func changeEntry(_ id: UUID, _ status: LotteryStatus) throws {
        try modify { try $0.advance(id, to: status) }
    }

    func saveEntry(_ entry: Entry, transition: LotteryStatus? = nil, link: Bool = false) throws {
        var item = entry
        try item.show.normalize()
        guard !item.show.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              item.quantity > 0, Expense(currency: item.currency, amount: item.price).valid else { throw LogError.invalid }
        try modify { next in
            if let i = next.entries.firstIndex(where: { $0.id == item.id }) {
                let old = next.entries[i]
                if let plan = old.plannedID, !old.show.matches(item.show) {
                    item.plannedID = nil
                    next.entries[i] = item
                    next.retainOrRemovePlan(plan)
                    try next.linkPlan(item.id)
                } else { next.entries[i] = item }
            } else { next.entries.append(item) }
            if let transition { try next.advance(item.id, to: transition) }
            if link { try next.linkPlan(item.id) }
        }
    }

    func feature<T>(_ feature: Premium, pro: Bool, _ operation: (inout Archive) throws -> T) throws -> T {
        var next = archive
        guard next.access.allows(feature, pro: pro) else { throw LogError.locked }
        let result = try operation(&next)
        if !pro { next.access.used.insert(feature) }
        try commit(next)
        return result
    }

    func renderCard(_ feature: Premium, data: Data, name: String, pro: Bool) throws -> URL {
        let key = feature.rawValue + ":" + Transfer.digest(data)
        if pro || archive.premiumArtifacts?.contains(key) == true {
            return try CardShare.file(data, name, ext: "png")
        }
        return try self.feature(feature, pro: false) { next in
            let file = try CardShare.file(data, name, ext: "png")
            var artifacts = next.premiumArtifacts ?? []
            artifacts.insert(key)
            next.premiumArtifacts = artifacts
            return file
        }
    }

    func url(_ item: Media) -> URL { media.appendingPathComponent(item.file) }
    func image(_ item: Media?) -> UIImage? {
        guard let item, item.kind == .photo else { return nil }
        return UIImage(contentsOfFile: url(item).path)
    }

    func addMedia(_ blobs: [Data], kind: Media.Kind, showID: UUID, pro: Bool) throws {
        guard !blobs.isEmpty, let index = archive.shows.firstIndex(where: { $0.id == showID }) else {
            throw LogError.media
        }
        var next = archive
        let charge = kind == .photo ? try next.access.photoFeature(
            existing: next.shows[index].photos.count, adding: blobs.count, pro: pro
        ) : nil
        var attachments: [String: Data] = [:]
        for blob in blobs {
            let item = Media(kind: kind)
            if kind == .photo {
                guard let image = UIImage(data: blob), let jpeg = MediaTools.jpeg(image) else { throw LogError.media }
                attachments[item.file] = jpeg
            } else {
                guard !blob.isEmpty else { throw LogError.media }
                attachments[item.file] = blob
            }
            next.shows[index].media.append(item)
            next.shows[index].generated = false
        }
        if let charge { next.access.used.insert(charge) }
        try commit(next, attachments: attachments)
    }

    func editMedia(_ item: Media, in id: UUID, action: String, replacement: Data? = nil) throws {
        guard let s = archive.shows.firstIndex(where: { $0.id == id }),
              let i = archive.shows[s].media.firstIndex(where: { $0.id == item.id }) else { throw LogError.invalid }
        var next = archive
        var show = next.shows[s]
        var attachments: [String: Data] = [:]
        switch action {
        case "remove":
            show.media.remove(at: i)
            if show.cover == item.id { show.cover = nil }
            if show.pin?.photo == item.id { show.pin = nil }
        case "cover": show.cover = item.id
        case "up":
            if i > 0 { show.media.swapAt(i, i - 1) }
        case "rotate", "crop":
            guard let replacement else { throw LogError.media }
            var new = item
            new.id = UUID()
            show.media[i] = new
            if show.cover == item.id { show.cover = new.id }
            if var pin = show.pin, pin.photo == item.id {
                let x = pin.x
                if action == "rotate" { pin.x = 1 - pin.y; pin.y = x }
                else {
                    pin.x = (pin.x - 0.1) / 0.8
                    pin.y = (pin.y - 0.1) / 0.8
                }
                pin.photo = new.id
                show.pin = pin.valid ? pin : nil
            }
            attachments[new.file] = replacement
        default: show.media[i] = item
        }
        next.shows[s] = show
        try commit(next, attachments: attachments)
    }

    func backup() throws -> Data {
        var attachments: [String: Data] = [:]
        for item in archive.shows.flatMap(\.media) { attachments[item.file] = try Data(contentsOf: url(item)) }
        let backup = Backup(archive: archive, media: attachments)
        _ = try backup.validated()
        return try JSONEncoder().encode(backup)
    }

    func restore(_ backup: Backup, merge: Bool) throws {
        let source = try backup.validated()
        var next = merge ? archive : source
        var attachments = backup.media
        if merge {
            let incoming = source.shows.filter { candidate in
                !next.shows.contains { $0.id == candidate.id || $0.matches(candidate) }
            }
            let files = Set(incoming.flatMap(\.media).map(\.file))
            attachments = attachments.filter { files.contains($0.key) }
            next.shows += incoming
            var ids: [UUID: UUID] = [:]
            for show in source.shows {
                ids[show.id] = next.shows.first { $0.id == show.id || $0.matches(show) }?.id
            }
            next.entries += source.entries.filter { e in !next.entries.contains { $0.id == e.id } }.map {
                var item = $0
                item.plannedID = item.plannedID.flatMap { ids[$0] }
                return item
            }
            next.library += source.library.filter { w in !next.library.contains { $0.id == w.id } }
            next.trips += source.trips.filter { t in !next.trips.contains { $0.id == t.id } }
            next.wished = Array(Set(next.wished + source.wished)).sorted()
            next.expenseCategories = Array(Set(next.expenseCategories + source.expenseCategories)).sorted()
            next.aliases.merge(source.aliases) { current, _ in current }
            next.milestones += source.milestones.filter { m in !next.milestones.contains { $0.id == m.id } }
            next.updateMilestones()
        }
        next.premiumArtifacts = (next.premiumArtifacts ?? []).union(source.premiumArtifacts ?? []).union(archive.premiumArtifacts ?? [])
        next.access.used.formUnion(archive.access.used)
        next.access.used.formUnion(source.access.used)
        next.savedShows = max(next.savedShows, archive.savedShows)
        try commit(next, attachments: attachments)
    }

    func reconcileReminders() {
        guard !Launch.fixture else { return }
        let previous = reminders
        previous?.cancel()
        let snapshot = archive
        reminders = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await ReminderCenter.replace(snapshot)
        }
    }
}

enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static let seed: Bool = {
        #if DEBUG
        return args.contains("-seed")
        #else
        return false
        #endif
    }()
    static let pro = args.contains("-fixture-pro") && seed
    static let paywall = args.contains("-paywall") && seed
    static let skipIntro = args.contains("-skip-intro") && seed
    static let state: String? = {
        guard seed, let index = args.firstIndex(of: "-state"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }()
    static let fixture = seed
    static let fixtureMedia = fixture && args.contains("-fixture-media")

    static var testPro: Bool {
        #if DEBUG
        pro
        #else
        false
        #endif
    }
}

@MainActor
final class Purchases: ObservableObject {
    static let productID = "com.hgsldswk.livelog.pro"
    @Published private(set) var product: Product?
    @Published private(set) var owned = false
    @Published private(set) var busy = false
    @Published var issue: String?
    var pro: Bool { owned || Launch.testPro }
    var price: String { product?.displayPrice ?? L("price") }

    func watch() async {
        await refresh()
        for await update in StoreKit.Transaction.updates {
            guard case .verified(let item) = update, item.productID == Self.productID else { continue }
            await refresh()
            await item.finish()
        }
    }

    func refresh() async {
        var active = false
        for await value in StoreKit.Transaction.currentEntitlements {
            if case let .verified(item) = value, item.productID == Self.productID, item.revocationDate == nil {
                active = true
            }
        }
        owned = active
    }

    func load() async {
        if product == nil { product = try? await Product.products(for: [Self.productID]).first }
    }

    func buy() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await load()
        guard let product else { issue = "purchase.unavailable"; return }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await refresh()
                await transaction.finish()
            case .success(.unverified): issue = "purchase.unavailable"
            case .pending: issue = "purchase.pending"
            case .userCancelled: break
            @unknown default: issue = "purchase.unavailable"
            }
        } catch { issue = "purchase.unavailable" }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !owned { issue = "purchase.none" }
        } catch { issue = "purchase.unavailable" }
    }
}

@MainActor
enum ReminderCenter {
    static func permission() async {
        guard !Launch.fixture else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func replace(_ snapshot: Archive) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("ll.") })
        guard snapshot.notifications else { return }
        let now = Date.now
        var requests: [(String, Date, String, UUID?)] = []
        for entry in snapshot.entries {
            for date in entry.paymentTimes(now: now) {
                requests.append(("ll.payment.\(entry.id).\(date.timeIntervalSince1970)", date, entry.show.title, entry.id))
            }
            if entry.reminders && [.upcoming, .applied, .waiting].contains(entry.status) {
                for (key, value) in [("apply", entry.status == .upcoming ? entry.application : nil),
                                     ("result", entry.status == .upcoming ? nil : entry.result)] {
                    if let value, value > now { requests.append(("ll.\(key).\(entry.id)", value, entry.show.title, entry.id)) }
                }
            }
        }
        for show in snapshot.shows {
            if let date = show.reminder, date > now, show.status == .planned {
                requests.append(("ll.show.\(show.id)", date, show.title, nil))
            }
            if show.anniversary, show.status == .attended, show.day.day > 0 {
                let year = LocalDay.today(in: show.zone).year
                for candidate in year...(min(year + 8, 2110)) {
                    if let date = try? LocalDay(year: candidate, month: show.day.month, day: show.day.day)
                        .instant(time: "10:00", zone: show.zone), date > now {
                        requests.append(("ll.anniversary.\(show.id)", date, show.title, nil))
                        break
                    }
                }
            }
        }
        for (id, date, title, entry) in requests.sorted(by: { $0.1 < $1.1 }).prefix(64) {
            guard !Task.isCancelled else { return }
            let body = UNMutableNotificationContent()
            body.title = L(id.hasPrefix("ll.payment") ? "deadline" : "reminder")
            body.body = title
            body.sound = .default
            if let entry { body.userInfo["entry"] = entry.uuidString }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: body, trigger: trigger))
        }
    }
}
