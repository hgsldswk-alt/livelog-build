
import SwiftUI

struct TemplateDates: View {
    @EnvironmentObject private var store: LogStore
    @EnvironmentObject private var route: Router
    let work: Work
    @State private var dates = ""
    @State private var shows: [Show] = []
    @State private var invalid: [Int] = []
    @State private var skipped = 0
    @State private var copySongs = true

    var body: some View {
        Form {
            Text(work.name).font(.headline)
            Text(L("template.dates.help")).minor()
            TextEditor(text: $dates).frame(minHeight: 110).accessibilityIdentifier("template-dates-input")
            Toggle(L("template.copy.songs"), isOn: $copySongs).accessibilityIdentifier("template-dates-songs")
            Button(L("preview")) { prepare() }.accessibilityIdentifier("template-dates-preview")
            if !invalid.isEmpty { Text(fmt("csv.errors", invalid.map(String.init).joined(separator: ", "))) }
            if skipped > 0 { Text(fmt("csv.duplicates", skipped)).minor() }
            ForEach(shows) { show in
                Text([show.day.text, show.time, show.title].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            Button(L("save")) { save() }.disabled(shows.isEmpty || !invalid.isEmpty)
                .accessibilityIdentifier("template-dates-save")
        }.modifier(PanelToolbar(title: "work.template"))
            .onChange(of: dates) { _, _ in shows = []; invalid = []; skipped = 0 }
            .onChange(of: copySongs) { _, _ in shows = []; invalid = []; skipped = 0 }
    }

    private func prepare() {
        shows = []; invalid = []; skipped = 0
        for (i, raw) in dates.split(whereSeparator: \.isNewline).enumerated() {
            do {
                var show = Show()
                try work.apply(to: &show)
                let tokens = raw.split(whereSeparator: \.isWhitespace)
                guard (1...2).contains(tokens.count) else { throw LogError.date }
                show.day = try LocalDay(String(tokens[0]))
                if tokens.count == 2 { show.time = String(tokens[1]) }
                if !copySongs { show.songs = [] }
                try show.normalize()
                if (store.archive.shows + shows).contains(where: { $0.matches(show) }) { skipped += 1 }
                else { shows.append(show) }
            } catch { invalid.append(i + 1) }
        }
    }

    private func save() {
        do {
            try store.modify { archive in
                for show in self.shows where !archive.shows.contains(where: { $0.matches(show) }) {
                    archive.shows.append(show)
                }
            }
            route.panel = nil
        } catch { store.report(error) }
    }
}
