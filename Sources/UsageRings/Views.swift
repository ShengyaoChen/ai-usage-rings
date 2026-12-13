import Combine
import SwiftUI
import UsageCore

struct Ring: View {
    let percent: Double?
    var size: CGFloat = 88
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            // A white disc keeps the red readable on any row colour.
            Circle().fill(.white).padding(-lineWidth / 2 - 4)
            Circle().stroke(Color.red.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: (percent ?? 0) / 100)
                .stroke(Color.red, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(percent.map { "\(Int($0.rounded()))%" } ?? "–")
                .font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.black)
        }
        .padding(lineWidth / 2 + 4)
        .frame(width: size, height: size)
    }
}

struct WindowView: View {
    let window: UsageWindow

    var body: some View {
        VStack(spacing: 4) {
            Ring(percent: window.percent)
            Text(window.label).font(.callout.weight(.medium)).padding(.top, 2)
            Text(resetText).font(.caption).opacity(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(window.label) usage \(Int(window.percent.rounded())) percent, \(resetText)")
    }

    private var resetText: String {
        guard let date = window.resetsAt else { return "No reset pending" }
        let minutes = Int(date.timeIntervalSinceNow / 60)
        if minutes < 1 { return "Resetting now" }
        if minutes < 60 { return "Resets in \(minutes)m" }
        if minutes < 24 * 60 { return "Resets in \(minutes / 60)h \(minutes % 60)m" }
        return "Resets in \(minutes / 1440)d \(minutes % 1440 / 60)h"
    }
}

struct AccountView: View {
    @ObservedObject var account: Account

    var body: some View {
        let look = AppLook.of(account.provider)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let icon = look.icon {
                    Image(nsImage: icon).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                }
                Text(account.provider.name).font(.headline)
                Spacer()
                switch account.state {
                case .connected: rowMenu
                case .hidden: quiet("Show") { account.setHidden(false) }
                case .signingIn: quiet("Cancel") { account.cancelSignIn() }
                case .signedOut: signInButton
                case .loading, .signingOut, .toolMissing: EmptyView()
                }
            }
            if !account.windows.isEmpty {
                HStack(alignment: .top) { ForEach(account.windows) { WindowView(window: $0) } }
            }
            if let note = account.problem ?? stateNote {
                Text(note).font(.caption).opacity(0.8).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(look.text)
        .padding(12)
        .background(look.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var rowMenu: some View {
        Menu {
            Button("Hide") { account.setHidden(true) }
            Button("Sign Out…") { account.confirmSignOut() }
        } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("\(account.provider.name) options")
    }

    private var signInButton: some View {
        Button { account.signIn() } label: {
            Text("Sign in…").font(.callout.weight(.medium)).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(.black.opacity(0.85), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var stateNote: String? {
        switch account.state {
        case .loading: "Loading…"
        case .signingOut: "Signing out…"
        case .signingIn: "Finish signing in in your browser. Google works there."
        case .connected: account.windows.isEmpty ? "No usage limits reported for this account." : nil
        case .signedOut, .toolMissing, .hidden: nil
        }
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.plain).font(.caption).opacity(0.8)
    }
}

/// The Refresh button, and how fresh the numbers are.
struct RefreshBar: View {
    /// Passes on changes from every account.
    private final class Model: ObservableObject {
        let accounts: [Account]
        private var subscriptions: [AnyCancellable] = []

        @MainActor init(_ accounts: [Account]) {
            self.accounts = accounts
            subscriptions = accounts.map { account in
                account.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            }
        }
    }

    @StateObject private var model: Model
    private let refresh: () -> Void

    init(accounts: [Account], refresh: @escaping () -> Void) {
        _model = StateObject(wrappedValue: Model(accounts))
        self.refresh = refresh
    }

    var body: some View {
        let shown = model.accounts.filter(\.isConnected)
        let isChecking = model.accounts.contains(where: \.isRefreshing)
        HStack(spacing: 6) {
            Button("Refresh", action: refresh).disabled(isChecking)
            if isChecking {
                ProgressView().controlSize(.mini)
                Text("Checking…")
            } else if shown.contains(where: { $0.problem != nil }) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Couldn't update")
            } else if let oldest = shown.compactMap(\.updatedAt).min() {
                // The oldest one, so this never claims more than is true for every ring.
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(Self.age(context.date.timeIntervalSince(oldest)))
                    }
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private static func age(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "Updated just now" }
        return minutes < 60 ? "Updated \(minutes) min ago" : "Updated \(minutes / 60) hr ago"
    }
}

/// How often usage is checked in the background.
enum RefreshInterval {
    static let key = "refreshMinutes"
    static let choices = [1, 3, 5, 15, 30, 60]
    static let standard = 3

    static var minutes: Int {
        let saved = UserDefaults.standard.integer(forKey: key)
        return choices.contains(saved) ? saved : standard
    }

    static func label(_ minutes: Int) -> String {
        switch minutes {
        case 1: "Every minute"
        case 60: "Every hour"
        default: "Every \(minutes) minutes"
        }
    }
}

/// Whether the menu bar shows percentages next to the rings.
enum MenuBarNumbers {
    static let key = "showPercentages"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key) }
}

struct PopoverView: View {
    let accounts: [Account]
    let refresh: () -> Void
    var intervalChanged: () -> Void = {}
    var numbersChanged: () -> Void = {}
    @AppStorage(RefreshInterval.key) private var minutes = RefreshInterval.standard
    @AppStorage(MenuBarNumbers.key) private var showsNumbers = true
    @ObservedObject private var loginItem = LoginItem.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(accounts) { AccountView(account: $0) }
            HStack {
                RefreshBar(accounts: accounts, refresh: refresh)
                Spacer()
                Menu {
                    Toggle("Launch at login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                    Toggle("Show percentages in menu bar", isOn: $showsNumbers)
                    Divider()
                    Picker("Check usage", selection: $minutes) {
                        ForEach(RefreshInterval.choices, id: \.self) { Text(RefreshInterval.label($0)).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "gearshape")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Settings")
                .accessibilityLabel("Settings")
                .onChange(of: minutes) { intervalChanged() }
                .onChange(of: showsNumbers) { numbersChanged() }
                Button("Quit") { NSApp.terminate(nil) }.padding(.leading, 8)
            }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
        .padding(12)
        .frame(width: 280)
    }
}

/// What sits in the menu bar: one small red ring and a percentage per connected service.
enum StatusImage {
    struct Item { let initial: String; let percent: Double?; let isStale: Bool; let color: NSColor }

    static func make(_ items: [Item], showsNumbers: Bool = MenuBarNumbers.isOn) -> NSImage {
        if items.count == 2, !showsNumbers { return nested(items) }
        let height: CGFloat = 20, ring: CGFloat = 18, gap: CGFloat = 2
        let spacing: CGFloat = showsNumbers ? 6 : 3
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let texts = items.map { $0.percent.map { "\(Int($0.rounded()))" } ?? "–" } // no % sign, to save room
        let widths = texts.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }
        let itemWidths = widths.map { showsNumbers ? ring + gap + $0 : ring }
        let width = items.isEmpty ? ring : itemWidths.reduce(0, +) + spacing * CGFloat(items.count - 1)

        // Drawn on demand, so the text colour follows the menu bar's light or dark look.
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            if items.isEmpty {
                draw(percent: nil, initial: "", x: 0, size: ring, height: height, alpha: 1)
            }
            var x: CGFloat = 0
            for (index, item) in items.enumerated() {
                let alpha: CGFloat = item.isStale ? 0.45 : 1
                draw(percent: item.percent, initial: item.initial, x: x, size: ring, height: height, alpha: alpha,
                     color: item.color)
                defer { x += itemWidths[index] + spacing }
                guard showsNumbers else { continue }
                let text = texts[index] as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: NSColor.labelColor.withAlphaComponent(alpha),
                ]
                let textHeight = text.size(withAttributes: attributes).height
                text.draw(at: NSPoint(x: x + ring + gap, y: (height - textHeight) / 2), withAttributes: attributes)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Both services in one icon: the first is the outer ring, the second the inner one.
    private static func nested(_ items: [Item]) -> NSImage {
        let size: CGFloat = 22
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            for (item, diameter) in zip(items, [size, 12]) {
                draw(percent: item.percent, initial: "", x: (size - diameter) / 2, size: diameter, height: size,
                     alpha: item.isStale ? 0.45 : 1, color: item.color)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(percent: Double?, initial: String, x: CGFloat, size: CGFloat, height: CGFloat, alpha: CGFloat,
                             color: NSColor = .systemRed) {
        let line: CGFloat = 3.5
        let center = NSPoint(x: x + size / 2, y: height / 2)
        let radius = (size - line) / 2
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = line
        color.withAlphaComponent(0.35 * alpha).setStroke()
        track.stroke()
        if let percent, percent > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * percent / 100, clockwise: true)
            arc.lineWidth = line
            color.withAlphaComponent(alpha).setStroke()
            arc.stroke()
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .heavy),
            .foregroundColor: NSColor.labelColor.withAlphaComponent(alpha),
        ]
        let letter = initial as NSString
        let letterSize = letter.size(withAttributes: attributes)
        letter.draw(at: NSPoint(x: center.x - letterSize.width / 2, y: center.y - letterSize.height / 2),
                    withAttributes: attributes)
    }
}
