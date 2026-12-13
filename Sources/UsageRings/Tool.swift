import Foundation

/// Finds and talks to the official command-line tools. They own the login; this app never sees it.
enum Tool {
    /// Candidates in order: the user's own install, then the copy inside the desktop app.
    static func find(_ provider: Provider) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var paths: [URL]
        switch provider {
        case .claude:
            paths = [home.appending(path: ".local/bin/claude"),
                     URL(filePath: "/opt/homebrew/bin/claude"), URL(filePath: "/usr/local/bin/claude")]
            if let bundled = bundledClaude(in: home) { paths.append(bundled) }
        case .chatGPT:
            paths = [URL(filePath: "/opt/homebrew/bin/codex"), URL(filePath: "/usr/local/bin/codex"),
                     home.appending(path: ".local/bin/codex"),
                     URL(filePath: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex")]
        }
        return paths.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// `claude-code/<version>/<build>/claude.app/Contents/MacOS/claude`, newest version first.
    private static func bundledClaude(in home: URL) -> URL? {
        let root = home.appending(path: "Library/Application Support/Claude/claude-code")
        let list = { (url: URL) -> [URL] in
            (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }
        return list(root)
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
            .flatMap { version in [version] + list(version) }
            .map { $0.appending(path: "claude.app/Contents/MacOS/claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func process(_ tool: URL, _ arguments: [String]) -> Process {
        // An empty folder of our own, so no project settings are picked up.
        let folder = URL.applicationSupportDirectory.appending(path: "AI Usage Rings")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = folder
        // A small, clean environment: API keys or tokens set elsewhere must not change whose usage this is.
        let current = ProcessInfo.processInfo.environment
        var environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY"] {
            environment[key] = current[key]
        }
        process.environment = environment
        return process
    }
}

/// A running tool that exchanges one JSON object per line.
final class JSONLineSession {
    private let process: Process
    private let input = Pipe(), output = Pipe()
    private let messages: AsyncStream<[String: Any]>

    init(_ tool: URL, _ arguments: [String]) throws {
        process = Tool.process(tool, arguments)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let handle = output.fileHandleForReading
        messages = AsyncStream { continuation in
            var buffer = Data()
            handle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty { // the tool exited
                    handle.readabilityHandler = nil
                    continuation.finish()
                    return
                }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 0x0A) {
                    let line = Data(buffer[buffer.startIndex..<end])
                    buffer = Data(buffer[buffer.index(after: end)...])
                    if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        continuation.yield(object)
                    }
                }
            }
        }
        // Writing to a tool that has already quit should fail quietly, not end this app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
    }

    func send(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        try? input.fileHandleForWriting.write(contentsOf: data)
    }

    /// The first message `match` accepts, or nil if the tool exits or time runs out.
    func wait<T>(seconds: Double, for match: ([String: Any]) -> T?) async -> T? {
        let process = process
        let deadline = Task {
            try await Task.sleep(for: .seconds(seconds))
            process.terminate() // ends the stream
        }
        defer { deadline.cancel() }
        return await withTaskCancellationHandler {
            for await message in messages {
                if let value = match(message) { return value }
            }
            return nil
        } onCancel: {
            process.terminate()
        }
    }

    func close() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}
