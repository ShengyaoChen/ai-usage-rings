import Combine
import SwiftUI
import UsageCore

/// How a ring refills after a check finds it near its limit: from empty to its number, with one turn on the way.
enum Refill {
    static let duration: TimeInterval = 1.8

    /// Where the refill is, from 0 (empty) to 1 (done), this long after it began. Starts and ends gently.
    static func progress(after time: TimeInterval) -> Double {
        let t = min(max(time / duration, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2
    }
}

struct Ring: View {
    let percent: Double?
    /// White on a coloured panel, otherwise the same colour as the text.
    let isWhite: Bool
    /// Near the limit: refill each time `checkedAt` changes.
    var isNearLimit = false
    var checkedAt: Date?
    var size: CGFloat = 80
    var lineWidth: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = isWhite ? AnyShapeStyle(.white) : AnyShapeStyle(.foreground)
        ZStack {
            Circle().stroke(style.opacity(0.22), lineWidth: lineWidth)
            arc(style, progress: 1)
                .keyframeAnimator(initialValue: Refill.duration, trigger: checkedAt) { _, time in
                    arc(style, progress: isNearLimit && !reduceMotion ? Refill.progress(after: time) : 1)
                } keyframes: { _ in
                    MoveKeyframe(0)
                    LinearKeyframe(Refill.duration, duration: Refill.duration)
                }
            Text(percent.map { "\(Int($0.rounded()))%" } ?? "–")
                .font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
    }

    private func arc(_ style: AnyShapeStyle, progress: Double) -> some View {
        Circle()
            .trim(from: 0, to: (percent ?? 0) / 100 * progress)
            .stroke(style, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90 - 360 * (1 - progress)))
    }
}

struct WindowView: View {
    let window: UsageWindow
    let isRingWhite: Bool
    let checkedAt: Date?

    var body: some View {
        VStack(spacing: 4) {
            Ring(percent: window.percent, isWhite: isRingWhite, isNearLimit: window.isNearLimit, checkedAt: checkedAt)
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
    var appOpened: () -> Void = {}

    var body: some View {
        let look = AppLook.of(account.provider)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let icon = look.icon {
                    Button {
                        account.provider.openApp()
                        appOpened()
                    } label: {
                        Image(nsImage: icon).resizable().frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open \(account.provider.name)")
                    .accessibilityLabel("Open \(account.provider.name)")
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
                HStack(alignment: .top) { ForEach(account.windows) { WindowView(window: $0, isRingWhite: !look.isNeutral, checkedAt: account.updatedAt) } }
            }
            if let note = account.problem ?? stateNote {
                Text(note).font(.caption).opacity(0.8).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .modifier(Card(look: look))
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

    @ViewBuilder private var signInButton: some View {
        if #available(macOS 26, *) {
            Button("Sign in…") { account.signIn() }
                .buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            Button { account.signIn() } label: {
                Text("Sign in…").font(.callout.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.black.opacity(0.85), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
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

/// How fresh the numbers are. Click to refresh.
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
        Button(action: refresh) {
            HStack(spacing: 5) {
                if isChecking {
                    ProgressView().controlSize(.mini).frame(width: 12, height: 12)
                    Text("Checking…")
                } else if shown.contains(where: { $0.problem != nil }) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).frame(width: 12)
                    Text("Couldn't update")
                } else {
                    if let oldest = shown.compactMap(\.updatedAt).min() {
                        // The oldest one, so this never claims more than is true for every ring.
                        TimelineView(.periodic(from: oldest, by: Self.messageTime)) { context in
                            let age = max(0, context.date.timeIntervalSince(oldest))
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.clockwise").frame(width: 12)
                                if age < Self.messageTime { Text("Updated just now") }
                            }
                            .help("Refresh (\(Self.describe(age)))")
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Refresh, \(Self.describe(age))")
                        }
                    } else {
                        Image(systemName: "arrow.clockwise").frame(width: 12)
                        Text("Refresh")
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(isChecking)
        .lineLimit(1)
        .fixedSize()
    }

    /// How long "Updated just now" stays up, in seconds.
    private static let messageTime: TimeInterval = 15

    private static func describe(_ age: TimeInterval) -> String {
        let minutes = Int(age / 60)
        if minutes < 1 { return "updated less than a minute ago" }
        return minutes < 60 ? "updated \(minutes) min ago" : "updated \(minutes / 60) hr ago"
    }
}

// Liquid Glass on macOS 26 and later, flat colours before that.

/// The panel behind each service.
private struct Card: ViewModifier {
    let look: AppLook

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            content
                .foregroundStyle(look.isNeutral ? Color.primary : look.text)
                .background {
                    // A fill rather than a glass tint: macOS drops tints when another app is in front,
                    // which left black text on dark grey.
                    shape.fill(look.isNeutral ? .clear : look.background.opacity(0.8)).glassEffect(.regular, in: shape)
                }
        } else {
            content
                .foregroundStyle(look.text)
                .background(look.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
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
    var appOpened: () -> Void = {}
    @AppStorage(RefreshInterval.key) private var minutes = RefreshInterval.standard
    @AppStorage(MenuBarNumbers.key) private var showsNumbers = true
    @ObservedObject private var loginItem = LoginItem.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(accounts) { AccountView(account: $0, appOpened: appOpened) }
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
                    Divider()
                    Button("Quit AI Usage Rings") { NSApp.terminate(nil) }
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
            }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
        .padding(12)
        .frame(width: 280)
    }
}

/// What sits in the menu bar: a ring per connected service, with its percentage inside, or both nested in one.
enum StatusImage {
    struct Item {
        let initial: String
        let percent: Double?
        let isStale: Bool
        let color: NSColor
        /// Less than 1 while the ring refills.
        var progress = 1.0
    }

    /// The same in every mode, so switching numbers on or off doesn't change the rings.
    private static let size: CGFloat = 22, line: CGFloat = 2.5

    static func make(_ items: [Item], showsNumbers: Bool = MenuBarNumbers.isOn) -> NSImage {
        if items.count == 2, !showsNumbers { return nested(items) }
        let spacing: CGFloat = 4
        let width = size * CGFloat(max(items.count, 1)) + spacing * CGFloat(max(items.count - 1, 0))

        // Drawn on demand, so the text colour follows the menu bar's light or dark look.
        let image = NSImage(size: NSSize(width: width, height: size), flipped: false) { _ in
            if items.isEmpty { draw(percent: nil, text: "", x: 0, diameter: size, alpha: 1) }
            for (index, item) in items.enumerated() {
                let number = item.percent.map { "\(Int($0.rounded()))" } ?? "–" // no % sign, to save room
                draw(percent: item.percent, text: showsNumbers ? number : item.initial,
                     x: CGFloat(index) * (size + spacing), diameter: size,
                     alpha: item.isStale ? 0.45 : 1, progress: item.progress, color: item.color)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Both services in one icon: the first is the outer ring, the second the inner one.
    private static func nested(_ items: [Item]) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            for (item, diameter) in zip(items, [size, size - 2 * (line + 2)]) {
                draw(percent: item.percent, text: "", x: (size - diameter) / 2, diameter: diameter,
                     alpha: item.isStale ? 0.45 : 1, progress: item.progress, color: item.color)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(percent: Double?, text: String, x: CGFloat, diameter: CGFloat, alpha: CGFloat,
                             progress: Double = 1, color: NSColor = .systemRed) {
        let center = NSPoint(x: x + diameter / 2, y: size / 2)
        let radius = (diameter - line) / 2
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = line
        color.withAlphaComponent(0.35 * alpha).setStroke()
        track.stroke()
        if let percent, percent * progress > 0 {
            let arc = NSBezierPath()
            let start = 90 + 360 * (1 - progress)
            arc.appendArc(withCenter: center, radius: radius, startAngle: start,
                          endAngle: start - 360 * percent / 100 * progress, clockwise: true)
            arc.lineWidth = line
            color.withAlphaComponent(alpha).setStroke()
            arc.stroke()
        }
        let isNumber = Int(text) != nil
        let font = isNumber
            ? NSFont.monospacedDigitSystemFont(ofSize: text.count > 2 ? 8 : 10.5, weight: .bold)
            : NSFont.systemFont(ofSize: 9, weight: .heavy)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.labelColor.withAlphaComponent(alpha),
            .kern: isNumber ? -0.4 : 0,
        ]
        let label = text as NSString
        let width = label.size(withAttributes: attributes).width - (isNumber ? -0.4 : 0)
        // Centred on the height of the digits, not the line, so they sit in the middle of the ring.
        let baseline = center.y - font.capHeight / 2
        label.draw(at: NSPoint(x: center.x - width / 2, y: baseline - ceil(-font.descender)), withAttributes: attributes)
    }
}
