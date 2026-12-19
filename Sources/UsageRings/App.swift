import AppKit
import Combine
import SwiftUI
import UsageCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let isDemo = CommandLine.arguments.contains("--demo")
    private lazy var accounts: [Account] = isDemo ? Demo.current : Provider.allCases.map(Account.init)
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var subscriptions: Set<AnyCancellable> = []
    private var timer: Timer?
    /// When each ring in the menu bar started refilling.
    private var refills: [Provider: Date] = [:]
    private var refillTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        popover.behavior = .transient
        let controller = NSHostingController(
            rootView: PopoverView(accounts: accounts, refresh: { [weak self] in self?.refreshNow() },
                                  intervalChanged: { [weak self] in self?.scheduleTimer() },
                                  numbersChanged: { [weak self] in self?.updateStatusItem() },
                                  appOpened: { [weak self] in self?.popover.close() }))
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller

        for account in accounts {
            account.objectWillChange
                .receive(on: RunLoop.main) // after the change has landed
                .sink { [weak self] in self?.updateStatusItem() }
                .store(in: &subscriptions)
            account.$updatedAt
                .dropFirst()
                .receive(on: RunLoop.main)
                .sink { [weak self, weak account] _ in if let account { self?.refillIfNearLimit(account) } }
                .store(in: &subscriptions)
        }
        updateStatusItem()

        // macOS moves the icon a moment after its width changes; keep the open dropdown under it.
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.publisher(for: name)
                .filter { [weak self] in ($0.object as? NSWindow) === self?.statusItem.button?.window }
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.recenterPopover() }
                .store(in: &subscriptions)
        }

        if isDemo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                let window = statusItem.button?.window
                print("menu bar item:", window?.frame ?? .zero, "shown:", window?.occlusionState.contains(.visible) ?? false)
                togglePopover()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                    print("popover:", popover.isShown, popover.contentViewController?.view.window?.frame ?? .zero,
                          "window:", popover.contentViewController?.view.window?.windowNumber ?? 0)
                    if CommandLine.arguments.contains("--toggle") { checkPopoverFollows() }
                    if let path = CommandLine.arguments.last, path.hasSuffix(".png") {
                        savePopover(to: path)
                        refreshNow()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
                            savePopover(to: path.replacingOccurrences(of: ".png", with: "-checking.png"))
                        }
                    }
                }
            }
            return
        }
        refresh()
        scheduleTimer()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func savePopover(to path: String) {
        guard let view = popover.contentViewController?.view,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }

    /// Switches the numbers off and on with the popover open, and prints how far off-centre it ends up.
    private func checkPopoverFollows() {
        func report(_ label: String) {
            guard let icon = statusItem.button?.window?.frame,
                  let panel = popover.contentViewController?.view.window?.frame else { return }
            print(label, "icon centre:", icon.midX, "width:", icon.width, "dropdown centre:", panel.midX, "open:", popover.isShown)
        }
        Task {
            for isOn in [true, false, true] {
                // Overrides the setting for this run only; the saved choice is untouched.
                UserDefaults.standard.setVolatileDomain([MenuBarNumbers.key: isOn], forName: UserDefaults.argumentDomain)
                updateStatusItem()
                try? await Task.sleep(for: .seconds(1.5))
                report("numbers \(isOn ? "on " : "off")")
            }
        }
    }

    @objc private func refresh() {
        for account in accounts { Task { await account.refresh() } }
    }

    private func scheduleTimer() {
        guard !isDemo else { return }
        self.timer?.invalidate()
        let seconds = TimeInterval(RefreshInterval.minutes * 60)
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = seconds / 10 // lets macOS group wake-ups to save power
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refreshNow() {
        for account in accounts { Task { await account.refresh(force: true) } }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            refresh()
            LoginItem.shared.reload()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func recenterPopover() {
        guard popover.isShown, let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// After a check: draws attention to a ring that's nearly full.
    private func refillIfNearLimit(_ account: Account) {
        guard account.headline?.isNearLimit == true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        refills[account.provider] = Date()
        guard refillTimer == nil else { return }
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refillStep() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refillTimer = timer
    }

    private func refillStep() {
        refills = refills.filter { Date().timeIntervalSince($0.value) < Refill.duration }
        if refills.isEmpty {
            refillTimer?.invalidate()
            refillTimer = nil
        }
        drawStatusItem()
    }

    private func drawStatusItem() {
        statusItem.button?.image = StatusImage.make(accounts.filter(\.isConnected).map { account in
            var item = account.statusItem
            if let start = refills[account.provider] { item.progress = Refill.progress(after: Date().timeIntervalSince(start)) }
            return item
        })
    }

    private func updateStatusItem() {
        let connected = accounts.filter(\.isConnected)
        drawStatusItem()
        let summary = connected.map { account in
            "\(account.provider.name) " + (account.headline.map { "\(Int($0.percent.rounded()))% (\($0.label))" } ?? "–")
        }.joined(separator: ", ")
        let isNested = connected.count == 2 && !MenuBarNumbers.isOn
        let legend = isNested ? "\nOuter ring: \(connected[0].provider.name). Inner ring: \(connected[1].provider.name)." : ""
        statusItem.button?.toolTip = summary.isEmpty ? "AI Usage Rings: sign in to start" : summary + legend
        statusItem.button?.setAccessibilityLabel(summary.isEmpty ? "AI Usage Rings" : summary)
    }
}

@main
@MainActor
enum Main {
    static let delegate = AppDelegate() // NSApplication only holds it weakly

    static func main() {
        let app = NSApplication.shared
        let arguments = CommandLine.arguments
        setlinebuf(stdout)
        app.setActivationPolicy(.accessory)
        if let index = arguments.firstIndex(of: "--snapshot"), arguments.count > index + 1 {
            Demo.snapshot(to: URL(fileURLWithPath: arguments[index + 1]))
            return
        }
        if arguments.contains("--probe") {
            Demo.probe()
        } else {
            app.delegate = delegate
        }
        app.run()
    }
}
