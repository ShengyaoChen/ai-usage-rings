import AppKit
import UsageCore

/// One service: its latest usage and sign-in state.
@MainActor
final class Account: ObservableObject, Identifiable {
    enum State { case loading, connected, signedOut, signingIn, signingOut, toolMissing, hidden }

    let provider: Provider
    @Published private(set) var state: State
    @Published private(set) var windows: [UsageWindow] = []
    @Published private(set) var problem: String?

    private var signInTask: Task<Void, Never>?
    @Published private(set) var isRefreshing = false
    /// When the numbers on screen were last confirmed by the service.
    @Published private(set) var updatedAt: Date?
    private let isDemo: Bool
    /// Goes up whenever the user changes something, so an older check can't overwrite it.
    private var generation = 0
    private var lastRefresh = Date.distantPast
    private var hiddenKey: String { "hidden.\(provider.rawValue)" }

    init(_ provider: Provider) {
        self.provider = provider
        isDemo = false
        state = UserDefaults.standard.bool(forKey: "hidden.\(provider.rawValue)") ? .hidden : .loading
    }

    /// Sample data, for screenshots.
    init(_ provider: Provider, demo: [UsageWindow], state: State = .connected) {
        self.provider = provider
        self.state = state
        isDemo = true
        windows = demo
        updatedAt = state == .connected ? Date() : nil
    }

    var isConnected: Bool { state == .connected }

    /// The window shown in the menu bar: the short session, or whatever exists.
    var headline: UsageWindow? { windows.first }

    var statusItem: StatusImage.Item {
        .init(initial: provider.initial, percent: headline?.percent, isStale: problem != nil,
              color: AppLook.of(provider).ring)
    }

    func refresh(force: Bool = false) async {
        guard ![.hidden, .signingIn, .signingOut].contains(state), !isRefreshing,
              force || Date().timeIntervalSince(lastRefresh) > 30 else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let started = generation
        let began = Date()
        let result: FetchResult = isDemo ? (windows.isEmpty ? .signedOut : .usage(windows)) : await provider.fetchUsage()
        if force { // a check can be too quick to notice; let the "Checking…" message register
            try? await Task.sleep(for: .seconds(max(0, 0.7 - Date().timeIntervalSince(began))))
        }
        lastRefresh = Date()
        guard started == generation else { return } // signed in, out or hidden meanwhile
        switch result {
        case .usage(let new):
            windows = new
            updatedAt = Date()
            problem = nil
            state = .connected
        case .signedOut:
            windows = []
            problem = nil
            state = .signedOut
        case .toolMissing:
            windows = []
            problem = provider.installHint
            state = .toolMissing
        case .failed(let message):
            problem = message // keep the last known numbers
            state = .connected
        }
    }

    func signIn() {
        guard state != .signingIn else { return }
        generation += 1
        state = .signingIn
        problem = nil
        signInTask = Task {
            let error = await provider.signIn()
            guard !Task.isCancelled else { return }
            state = .loading
            await refresh(force: true)
            if state == .signedOut { problem = error }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        state = .signedOut
    }

    /// Signs the official tool out, after asking.
    func confirmSignOut() {
        let alert = NSAlert()
        alert.messageText = "Sign out of \(provider.name)?"
        alert.informativeText = provider.signOutWarning
        alert.addButton(withTitle: "Sign Out")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, state == .connected else { return }
        generation += 1
        state = .signingOut
        problem = nil
        Task {
            if await provider.signOut() {
                windows = []
                state = .signedOut
            } else {
                problem = "Couldn't sign out. Try again."
                state = .connected
            }
        }
    }

    /// Stops showing this service. The login belongs to the official tool, so it is left alone.
    func setHidden(_ hidden: Bool) {
        generation += 1
        UserDefaults.standard.set(hidden, forKey: hiddenKey)
        windows = []
        problem = nil
        state = hidden ? .hidden : .loading
        if !hidden { Task { await refresh(force: true) } }
    }
}
