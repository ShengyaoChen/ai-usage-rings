import SwiftUI
import UsageCore

/// Development helpers: `--demo [--signed-out | --near-limit] [picture.png]`, `--snapshot <folder>` and `--probe`.
@MainActor
enum Demo {
    static let accounts = [
        Account(.claude, demo: [
            UsageWindow(label: "5-hour", percent: 42, resetsAt: Date(timeIntervalSinceNow: 8_100)),
            UsageWindow(label: "Weekly", percent: 18, resetsAt: Date(timeIntervalSinceNow: 280_000)),
        ]),
        Account(.chatGPT, demo: [
            UsageWindow(label: "5-hour", percent: 76, resetsAt: Date(timeIntervalSinceNow: 2_500)),
            UsageWindow(label: "Weekly", percent: 35, resetsAt: Date(timeIntervalSinceNow: 400_000)),
        ]),
    ]

    static let signedOut = Provider.allCases.map { Account($0, demo: [], state: .signedOut) }
    static let nearLimit = [
        Account(.claude, demo: [
            UsageWindow(label: "5-hour", percent: 94, resetsAt: Date(timeIntervalSinceNow: 2_500)),
            UsageWindow(label: "Weekly", percent: 61, resetsAt: Date(timeIntervalSinceNow: 280_000)),
        ]),
        Account(.chatGPT, demo: [
            UsageWindow(label: "5-hour", percent: 35, resetsAt: Date(timeIntervalSinceNow: 8_100)),
            UsageWindow(label: "Weekly", percent: 97, resetsAt: Date(timeIntervalSinceNow: 400_000)),
        ]),
    ]
    static var current: [Account] {
        if CommandLine.arguments.contains("--signed-out") { return signedOut }
        return CommandLine.arguments.contains("--near-limit") ? nearLimit : accounts
    }

    /// Renders the interface with sample data to PNG files.
    static func snapshot(to folder: URL) {
        for (scheme, look) in [(ColorScheme.light, NSAppearance.Name.aqua), (.dark, .darkAqua)] {
            NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
                for (name, set) in [("connected", accounts), ("claude-only", [accounts[0]]),
                                    ("chatgpt-only", [accounts[1]]), ("signed-out", signedOut)] {
                    let view = VStack(alignment: .trailing, spacing: 12) {
                        Image(nsImage: StatusImage.make(set.filter(\.isConnected).map(\.statusItem)))
                        PopoverView(accounts: set, refresh: {})
                    }
                    .padding(12)
                    .background(scheme == .dark ? Color(white: 0.15) : .white)
                    .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 3
                    guard let image = renderer.cgImage else { continue }
                    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                    try? png?.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
                }
            }
        }
    }

    /// Asks each service for usage once and prints the outcome.
    static func probe() {
        Task {
            print("Launch at login:", LoginItem.shared.isOn)
            for provider in Provider.allCases { print(provider.name, await provider.fetchUsage()) }
            exit(0)
        }
    }
}
