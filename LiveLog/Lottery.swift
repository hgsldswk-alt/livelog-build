
import SwiftUI

struct LotteryView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    @Environment(\.openURL) private var open
    private var payments: [Entry] {
        store.archive.entries.filter { $0.status == .won }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }
    private var waiting: [Entry] { store.archive.entries.filter { [.upcoming, .applied, .waiting].contains($0.status) } }
    private var history: [Entry] { store.archive.entries.filter { [.paid, .lost].contains($0.status) } }
    private var today: Int {
        payments.filter { entry in
            guard let deadline = entry.deadline else { return false }
            return LocalDay.today(in: entry.show.zone) == LocalDay.today(in: entry.show.zone, now: deadline)
        }.count
    }

    var body: some View {
        ScrollViewReader { scroll in
            VStack(alignment: .leading, spacing: 13) {
                Header(title: "lottery", subtitle: fmt("lottery.today", today)) {
                    Menu {
                        Button(L("add.entry")) { route.present(.entry(Entry())) }.accessibilityIdentifier("lottery-new")
                        Button(L("batch")) { route.present(.blast) }.accessibilityIdentifier("lottery-batch")
                    } label: {
                        Image(systemName: "plus").font(.title3.bold()).frame(width: 44, height: 44)
                            .foregroundStyle(Theme.blue).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    }.accessibilityLabel(L("add.entry")).accessibilityIdentifier("lottery-add")
                }
                segments

                if route.segment == "payment" {
                    ForEach(payments) { entry in payment(entry).id(entry.id) }
                }
                if route.segment == "waiting" || (route.segment == "payment" && !waiting.isEmpty) {
                    section("lottery.waiting", items: waiting)
                }
                if route.segment == "lost" || route.segment == "payment" {
                    let lost = history.filter { $0.status == .lost }
                    if !lost.isEmpty && lost.count == store.archive.entries.count {
                        StateCard(art: 5, title: "state.lost", action: "lottery.history", id: "state-lost", fill: Theme.tint) {
                            route.segment = "lost"
                            withAnimation { scroll.scrollTo("history", anchor: .top) }
                        }
                    }
                    section("lottery.history", items: route.segment == "lost" ? lost : history).id("history")
                }
            }.screen()
                .onChange(of: route.due, initial: true) { _, id in
                    if let id {
                        if payments.contains(where: { $0.id == id }) { withAnimation { scroll.scrollTo(id, anchor: .top) } }
                        else if let entry = store.archive.entries.first(where: { $0.id == id }) { route.present(.entry(entry)) }
                    }
                }
        }
    }

    private var segments: some View {
        let items = [("payment", "payment.waiting"), ("waiting", "lottery.waiting"), ("lost", "lottery.lost")]
        return HStack(spacing: 4) {
            ForEach(items, id: \.0) { value, title in
                let selected = route.segment == value
                Button { route.segment = value } label: {
                    Text(L(title)).font(.caption.bold()).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Theme.actionInk : Theme.muted)
                        .background(selected ? Theme.surface : .clear, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("lottery-segment-" + value)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(4).background(Theme.tint, in: RoundedRectangle(cornerRadius: 14))
    }

    private func section(_ name: String, items: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L(name)).font(.headline)
                Spacer()
                Text(fmt("items", items.count)).minor()
            }
            ForEach(items) { entry in
                LineButton(title: entry.show.title,
                           sub: (entry.paidAt ?? entry.result).map { stamp($0, zone: entry.show.zone) } ?? entry.show.day.text,
                           icon: entry.status == .paid ? "checkmark" : "diamond",
                           id: "entry-\(entry.status.rawValue)-\(entry.id)", gold: waiting.contains(entry),
                           value: L("lottery." + entry.status.rawValue)) { route.present(.entry(entry)) }
            }
        }
    }

    private func payment(_ entry: Entry) -> some View {
        let overdue = (entry.deadline ?? .distantFuture) < .now
        let dueToday = entry.deadline.map { LocalDay.today(in: entry.show.zone, now: $0) == entry.show.sameDayToday } ?? false
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                Button { route.present(.entry(entry)) } label: {
                    VStack(alignment: .leading) {
                        Text(entry.show.title).font(.headline)
                        Text([entry.show.day.text, entry.show.venue].filter { !$0.isEmpty }.joined(separator: " · ")).minor()
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("payment-entry-\(entry.id)")
                Spacer()
                if overdue || dueToday {
                    Text(L(overdue ? "due.over" : "due.today")).font(.caption2.bold()).padding(6)
                        .background(Theme.coral.opacity(0.28), in: Capsule()).foregroundStyle(Theme.red)
                }
            }
            if overdue {
                HStack {
                    Illustration(id: 4).frame(width: 42, height: 42)
                    Text(L("state.overdue")).font(.subheadline.bold()).foregroundStyle(Theme.red)
                }.accessibilityIdentifier("state-overdue")
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(L("deadline")).minor()
                Text(entry.deadline.map { stamp($0, zone: entry.show.zone) } ?? L("unset")).font(.title2.bold()).monospacedDigit().foregroundStyle(overdue || dueToday ? Theme.red : Theme.ink)
            }
            Text([fmt("tickets", entry.quantity), optional(entry.price.map { money([entry.currency: $0]) } ?? ""),
                  entry.plannedID == nil ? "" : L("plan.linked")].filter { !$0.isEmpty }.joined(separator: " · ")).minor()
            HStack {
                Action(title: "lottery.paid", icon: "checkmark", id: "mark-paid") { change(entry, .paid) }
                Action(title: "ticket.info", icon: "arrow.up.right", id: "payment-link", primary: false) {
                    if let url = MediaTools.webURL(entry.link) { open(url) }
                    else { route.present(.entry(entry)) }
                }
            }
            if entry.plannedID == nil {
                Action(title: "plan.create", icon: "calendar.badge.plus", id: "entry-create-plan", primary: false) {
                    do { try store.modify { try $0.linkPlan(entry.id) } } catch { store.report(error) }
                }
            }
        }.card(fill: overdue ? Theme.paleCoral : Theme.surface)
            .foregroundStyle(overdue ? Theme.red : Theme.ink)
            .overlay { RoundedRectangle(cornerRadius: 17).stroke(dueToday || overdue ? Theme.coral.opacity(0.5) : Theme.line) }
    }

    private func change(_ entry: Entry, _ status: LotteryStatus) {
        do { try store.changeEntry(entry.id, status) } catch { store.report(error) }
    }
}
