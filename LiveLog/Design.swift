
import SwiftUI
import UIKit

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }
func fmt(_ key: String, _ arguments: CVarArg...) -> String { String(format: L(key), locale: .current, arguments: arguments) }

enum Theme {
    static let blue = Color(rgb: 0x2B4C9B)
    static let yellow = Color(rgb: 0xF6D365)
    static let night = Color(rgb: 0x101A3A)
    static let paper = adaptive(0xF5F7FC, 0x0C152C)
    static let surface = adaptive(0xFFFFFF, 0x1B2848)
    static let actionInk = adaptive(0x2B4C9B, 0xB7CCFF)
    static let coral = Color(rgb: 0xFF7A6B)
    static let paleCoral = Color(rgb: 0xFFF0EC)
    static let red = Color(rgb: 0x842E27)
    static let ink = adaptive(0x172544, 0xECF1FF)
    static let muted = adaptive(0x52627D, 0xBAC6DF)
    static let line = adaptive(0xDDE5F2, 0x344364)
    static let tint = adaptive(0xEAF0FD, 0x253659)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
    static let colors = [
        "2B4C9B", "F6D365", "101A3A", "315E86", "0F6978", "196A5C", "495E46", "617C49",
        "777235", "9A702E", "A65031", "9B4938", "8C3545", "6B3135", "383B43", "52627D",
        "6D7F9C", "889DB6", "A0BACB", "C0D9D4", "D0E1A3", "E5BE78", "E6D6B9", "EAF0FD"
    ]
}
extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    init(hex: String) { self.init(rgb: UInt32(hex, radix: 16) ?? 0x2B4C9B) }
}
extension View {
    func card(padding: CGFloat = 13, fill: Color = Theme.surface) -> some View {
        self.padding(padding).background(fill, in: RoundedRectangle(cornerRadius: 17))
            .shadow(color: Theme.night.opacity(0.08), radius: 6, x: 0, y: 3)
    }
    func minor() -> some View { self.font(.subheadline).foregroundStyle(Theme.muted) }
    func screen() -> some View {
        ScrollView {
            self.frame(maxWidth: 610).padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 26)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }
}

struct Action: View {
    let title: String
    let icon: String
    let id: String
    var primary = true
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            Label(L(title), systemImage: icon)
                .font(.subheadline.weight(.bold)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.horizontal, 6)
                .foregroundStyle(primary ? .white : Theme.actionInk)
                .background(primary ? Theme.blue : Theme.tint, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct IconAction: View {
    let title: String
    let icon: String
    let id: String
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            Image(systemName: icon).font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(Theme.actionInk)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).stroke(Theme.line) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(title))
        .accessibilityIdentifier(id)
    }
}

struct Header<Content: View>: View {
    let title: String
    var subtitle = ""
    @ViewBuilder var trailing: () -> Content

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty { Text(subtitle).minor() }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

struct Glyph: View {
    let icon: String
    var gold = false
    var body: some View {
        Image(systemName: icon)
            .font(.body.weight(.semibold)).frame(width: 38, height: 38)
            .background(gold ? Theme.yellow.opacity(0.48) : Theme.tint, in: RoundedRectangle(cornerRadius: 11))
            .foregroundStyle(gold ? Theme.night : Theme.actionInk)
            .accessibilityHidden(true)
    }
}

struct LineButton: View {
    let title: String
    var sub = ""
    let icon: String
    let id: String
    var gold = false
    var value = ""
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Glyph(icon: icon, gold: gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.bold())
                    if !sub.isEmpty { Text(sub).minor() }
                }
                Spacer(minLength: 4)
                if !value.isEmpty { Text(value).font(.caption.bold()).foregroundStyle(Theme.actionInk) }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 44).card(padding: 9)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct Illustration: View {
    let id: Int
    var body: some View { Image("status-\(String(format: "%02d", id))").resizable().scaledToFit().accessibilityHidden(true) }
}

struct StateCard: View {
    let art: Int
    let title: String
    let action: String
    let id: String
    var fill: Color = Theme.surface
    var ink = Theme.ink
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Illustration(id: art).frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 7) {
                    Text(L(title)).font(.headline).foregroundStyle(ink)
                    Text(L(action)).font(.caption.bold()).foregroundStyle(ink)
                }
                Spacer(minLength: 0)
            }
            .card(fill: fill)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

func money(_ values: [String: Decimal]) -> String {
    values.keys.sorted().map { key in
        let amount = values[key]!
        return amount.formatted(.currency(code: key)) + " " + key
    }.joined(separator: " · ")
}

func categoryName(_ key: String) -> String { Show.categories.contains(key) ? L("category." + key) : key }
func expenseName(_ key: String) -> String { Expense.categories.contains(key) ? L("expense." + key) : key }
func optional(_ value: String) -> String { value.isEmpty ? L("unset") : value }
func stamp(_ date: Date, zone: String) -> String {
    var style = Date.FormatStyle().month(.twoDigits).day(.twoDigits).hour().minute()
    style.timeZone = TimeZone(identifier: zone) ?? .current
    return date.formatted(style)
}
