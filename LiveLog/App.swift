
import SwiftUI
import StoreKit
import UIKit
import UserNotifications
import UniformTypeIdentifiers

enum Tab: String, CaseIterable {
    case home, record, lottery, recap
    var icon: String {
        switch self {
        case .home: "house"
        case .record: "text.book.closed"
        case .lottery: "diamond"
        case .recap: "chart.bar.xaxis"
        }
    }
}

enum Route: Hashable {
    case show(UUID), settings, library, work(UUID), statistics, songs, trips, wishes, venue(String), privacy
}

enum Panel: Identifiable {
    case paywall, show(Show, Bool, customColor: Bool = false), entry(Entry), pin(UUID, draft: SeatPin? = nil), photo(UUID, Media)
    case fields, work(Work, Bool), receive, csv, backup, blast, playlist(UUID)
    case share([Any]), send(Imported, source: UUID? = nil), card(UUID), milestone(Milestone), trip(Trip), templateDates(Work)

    var id: String {
        switch self {
        case .paywall: "paywall"
        case .show: "show"
        case .entry: "entry"
        case .pin: "pin"
        case .photo: "photo"
        case .fields: "fields"
        case .work: "work"
        case .receive: "receive"
        case .csv: "csv"
        case .backup: "backup"
        case .blast: "blast"
        case .playlist: "playlist"
        case .share: "share"
        case .send: "send"
        case .card: "card"
        case .milestone: "milestone"
        case .trip: "trip"
        case .templateDates: "template-dates"
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var tab: Tab = .home
    @Published var path: [Route] = []
    @Published var panel: Panel?
    @Published var calendar = false
    @Published var due: UUID?
    @Published var segment = "payment"
    @Published var year = LocalDay.today(in: TimeZone.current.identifier).year
    @Published var fields = ShareFields()
    @Published var reviewPending = false
    var incomingURL: URL?
    private var pending: Panel?
    private var returnAfterPaywall: Panel?

    func go(_ tab: Tab) {
        self.tab = tab
        path = []
    }

    func show(_ route: Route) { path.append(route) }

    func present(_ next: Panel) {
        if panel == nil { panel = next }
        else { pending = next; panel = nil }
    }

    func upgrade(returnTo draft: Panel? = nil) {
        returnAfterPaywall = draft
        present(.paywall)
    }

    func finishPaywall() {
        panel = nil
    }

    func nextPanel() {
        if let pending {
            self.pending = nil
            panel = pending
        } else if let original = returnAfterPaywall {
            returnAfterPaywall = nil
            panel = original
        }
    }

    func openPayment(_ id: UUID) {
        go(.lottery)
        segment = "payment"
        due = id
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var entry: UUID?
    static weak var store: LogStore?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse) async {
        let raw = response.notification.request.content.userInfo["entry"] as? String
        guard let raw, let id = UUID(uuidString: raw) else { return }
        await MainActor.run {
            if let store = AppDelegate.store { store.payment = id }
            else { AppDelegate.entry = id }
        }
    }
}

@main
struct LiveLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = LogStore()
    @StateObject private var purchase = Purchases()
    @StateObject private var route = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(purchase)
                .environmentObject(route)
                .tint(Theme.actionInk)
                .preferredColorScheme(store.archive.dark ? .dark : .light)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var purchase: Purchases
    @EnvironmentObject private var route: Router
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("seen-intro") private var seen = false
    @AppStorage("reviewed-version") private var reviewed = ""
    @State private var started = false

    var body: some View {
        NavigationStack(path: $route.path) {
            Group {
                switch route.tab {
                case .home: HomeView()
                case .record: RecordList()
                case .lottery: LotteryView()
                case .recap: RecapView()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { target in
                destination(target)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if showTabs { tabs } }
        .sheet(item: $route.panel, onDismiss: route.nextPanel) { panel in
            NavigationStack {
                panelContent(panel)
                    .alert(L("notice"), isPresented: Binding(
                        get: { self.store.issue != nil },
                        set: { if !$0 { self.store.issue = nil } }
                    )) {
                        Button(L("ok"), role: .cancel) {}.accessibilityIdentifier("sheet-alert-ok")
                    } message: { Text(L(self.store.issue ?? "")) }
            }
                .tint(Theme.actionInk)
        }
        .alert(L("notice"), isPresented: Binding(
            get: { store.issue != nil && route.panel == nil },
            set: { if !$0 { store.issue = nil } }
        )) {
            Button(L("ok"), role: .cancel) {}.accessibilityIdentifier("alert-ok")
        } message: { Text(L(store.issue ?? "")) }
        .task { await purchase.watch() }
        .task { start() }
        .onChange(of: store.payment) { _, id in if let id { route.openPayment(id); store.payment = nil } }
        .onChange(of: store.archive.savedShows) { _, count in if count >= 3 { route.reviewPending = true } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { store.reconcileReminders() } }
        .task(id: canReview) {
            guard canReview else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, canReview else { return }
            reviewed = version
            route.reviewPending = false
            requestReview()
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            route.incomingURL = url
            if url.isFileURL && url.pathExtension.lowercased() == "livelog" { route.present(.backup) }
            else if url.isFileURL { route.present(.receive) }
        }
    }

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }
    private var canReview: Bool {
        route.reviewPending && route.path.isEmpty && route.tab == .home && route.panel == nil
            && store.issue == nil && store.notice == nil && scenePhase == .active && reviewed != version && !Launch.fixture
    }

    private var showTabs: Bool {
        guard let last = route.path.last else { return true }
        if case .show = last { return true }
        return false
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { tab in
                let active = route.path.isEmpty ? route.tab == tab : tab == .record
                Button {
                    if tab == .record { route.calendar = false }
                    route.go(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon).font(.body.weight(.medium))
                        Text(L("tab." + tab.rawValue)).font(.caption2.bold())
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(active ? Theme.actionInk : Theme.muted)
                    .background(active ? Theme.tint : .clear, in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab-" + tab.rawValue)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(.horizontal, 13).padding(.top, 6).background(Theme.surface)
    }

    private func start() {
        guard !started else { return }
        started = true
        AppDelegate.store = store
        if store.archive.savedShows >= 3 { route.reviewPending = true }
        store.reconcileReminders()
        if let id = AppDelegate.entry { route.openPayment(id); AppDelegate.entry = nil }
        if Launch.fixture {
            let state = Launch.state
            if state == "lost" { route.go(.lottery); route.segment = "lost" }
            if state == "year" { route.year -= 1; route.go(.recap) }
            if ["denied", "unknown"].contains(state ?? ""), let show = store.archive.shows.first {
                route.go(.record); route.show(.show(show.id))
            }
            if Launch.paywall { route.present(.paywall) }
        } else if !seen {
            seen = true
            route.present(.paywall)
        }
    }

    @ViewBuilder private func destination(_ target: Route) -> some View {
        switch target {
        case .show(let id): DetailView(id: id)
        case .settings: SettingsView()
        case .library: LibraryView()
        case .work(let id): WorkDetail(id: id)
        case .statistics: StatisticsView()
        case .songs: SongIndex()
        case .trips: TripsView()
        case .wishes: WishesView()
        case .venue(let venue): VenueHistory(venue: venue)
        case .privacy: Text(L("privacy.body")).padding().navigationTitle(L("privacy"))
        }
    }

    @ViewBuilder private func panelContent(_ panel: Panel) -> some View {
        switch panel {
        case .paywall: Paywall()
        case .show(let value, let push, let changed): ShowEditor(show: value, push: push, restoreColorChange: changed)
        case .entry(let value): EntryEditor(entry: value)
        case .pin(let id, let draft): PinEditor(id: id, draft: draft)
        case .photo(let id, let item): MediaEditor(id: id, item: item)
        case .fields: PrivacyFields()
        case .work(let value, let edit): WorkEditor(value: value, editing: edit)
        case .receive: ReceiveView()
        case .csv: CSVImport()
        case .backup: BackupImport()
        case .blast: BatchEntries()
        case .playlist(let id): PlaylistView(id: id)
        case .share(let values): ShareSheet(values: values).modifier(PanelToolbar(title: "share"))
        case .send(let value, let source): SendView(value: value, source: source)
        case .card(let id): SingleCardView(id: id)
        case .milestone(let milestone): MilestoneView(milestone: milestone)
        case .trip(let trip): TripEditor(trip: trip)
        case .templateDates(let work): TemplateDates(work: work)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let values: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: values, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct PanelToolbar: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let title: String
    func body(content: Content) -> some View {
        content.navigationTitle(L(title)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("close")) { dismiss() }.accessibilityIdentifier("panel-close")
                }
            }
    }
}
