import AppKit
import UsageCore

enum FetchResult {
    case usage([UsageWindow])
    case signedOut
    case toolMissing
    case failed(String)
}

enum Provider: String, CaseIterable, Identifiable {
    case claude, chatGPT

    var id: String { rawValue }
    var name: String { self == .claude ? "Claude" : "ChatGPT" }
    var initial: String { self == .claude ? "C" : "G" }
    var installHint: String {
        self == .claude ? "Install Claude Code or the Claude app to show usage."
                        : "Install Codex or the ChatGPT app to show usage."
    }

    // MARK: Usage

    func fetchUsage() async -> FetchResult {
        guard let tool = Tool.find(self) else { return .toolMissing }
        do {
            return self == .claude ? try await claudeUsage(tool) : try await chatGPTUsage(tool)
        } catch {
            return .failed("Couldn't start \(tool.lastPathComponent)")
        }
    }

    /// Asks Claude Code for plan limits. No prompt is sent, so this uses no tokens.
    private func claudeUsage(_ tool: URL) async throws -> FetchResult {
        let session = try JSONLineSession(tool, [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--no-session-persistence", "--safe-mode", "--strict-mcp-config", "--tools", "",
        ])
        defer { session.close() }
        for (id, subtype) in [("1", "initialize"), ("2", "get_usage")] {
            session.send(["type": "control_request", "request_id": id, "request": ["subtype": subtype]])
        }
        let reply = await session.wait(seconds: 30) { message -> [String: Any]? in
            guard let response = message["response"] as? [String: Any],
                  response["request_id"] as? String == "2" else { return nil }
            return response
        }
        guard let reply else { return .failed("Claude didn't answer") }
        guard let usage = reply["response"] as? [String: Any] else {
            return .failed("This version of Claude Code can't report usage")
        }
        if let limits = usage["rate_limits"] as? [String: Any] {
            return parse { try UsageParser.claude(limits) }
        }
        if usage["rate_limits_available"] as? Bool == true { return .failed("Claude's limits are unavailable right now") }
        return usage["subscription_type"] is String ? .usage([]) : .signedOut
    }

    private func chatGPTUsage(_ tool: URL) async throws -> FetchResult {
        let session = try startCodex(tool)
        defer { session.close() }
        session.send(["id": 2, "method": "account/rateLimits/read"])
        guard let reply = await session.wait(seconds: 30, for: { $0["id"] as? Int == 2 ? $0 : nil }) else {
            return .failed("ChatGPT didn't answer")
        }
        if let error = reply["error"] as? [String: Any] {
            let message = (error["message"] as? String ?? "").lowercased()
            let needsLogin = ["authentication required", "401", "unauthorized", "log in", "sign in", "refresh token"]
            return needsLogin.contains { message.contains($0) } ? .signedOut : .failed("ChatGPT's limits are unavailable right now")
        }
        return parse { try UsageParser.chatGPT(reply["result"] as? [String: Any] ?? [:]) }
    }

    private func parse(_ body: () throws -> [UsageWindow]) -> FetchResult {
        do { return .usage(try body()) } catch { return .failed("\(name) changed its usage format") }
    }

    private func startCodex(_ tool: URL) throws -> JSONLineSession {
        let session = try JSONLineSession(tool, ["app-server"])
        let client = ["name": "usage_rings", "title": "AI Usage Rings", "version": "1.0"]
        session.send(["id": 1, "method": "initialize", "params": ["clientInfo": client]])
        session.send(["method": "initialized"])
        return session
    }

    // MARK: Signing in

    /// Opens the official login in the default browser and waits for it. Returns an error to show, if any.
    @MainActor
    func signIn() async -> String? {
        guard let tool = Tool.find(self) else { return installHint }
        do {
            switch self {
            case .claude: return try await claudeSignIn(tool)
            case .chatGPT: return try await chatGPTSignIn(tool)
            }
        } catch {
            return "Couldn't start \(tool.lastPathComponent)"
        }
    }

    /// `claude auth login` opens the browser itself and exits when the login is done.
    private func claudeSignIn(_ tool: URL) async throws -> String? {
        let status = try await run(tool, ["auth", "login", "--claudeai"], seconds: 600)
        return status == 0 ? nil : "Sign-in didn't finish. Try again."
    }

    /// Runs a tool to completion and returns its exit status.
    private func run(_ tool: URL, _ arguments: [String], seconds: Double) async throws -> Int32? {
        let process = Tool.process(tool, arguments)
        let input = Pipe() // kept open: the login may also offer to read a pasted code
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let (exits, exited) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { exited.yield($0.terminationStatus); exited.finish() }
        try process.run()
        let deadline = Task { try await Task.sleep(for: .seconds(seconds)); process.terminate() }
        defer { deadline.cancel(); try? input.fileHandleForWriting.close() }
        return await withTaskCancellationHandler {
            await exits.first { _ in true }
        } onCancel: {
            process.terminate()
        }
    }

    // MARK: Signing out

    var signOutWarning: String {
        self == .claude ? "This also signs you out of Claude Code in the terminal. Your browser stays signed in."
                        : "This also signs you out of Codex, and the ChatGPT app may ask you to sign in again. Your browser stays signed in."
    }

    /// Returns whether the official tool signed out.
    func signOut() async -> Bool {
        guard let tool = Tool.find(self) else { return false }
        return (try? await run(tool, self == .claude ? ["auth", "logout"] : ["logout"], seconds: 30)) == 0
    }

    @MainActor
    private func chatGPTSignIn(_ tool: URL) async throws -> String? {
        let session = try startCodex(tool)
        defer { session.close() }
        session.send(["id": 2, "method": "account/login/start", "params": ["type": "chatgpt"]])
        let reply = await session.wait(seconds: 30) { $0["id"] as? Int == 2 ? $0 : nil }
        guard let result = reply?["result"] as? [String: Any],
              let url = (result["authUrl"] as? String).flatMap(URL.init(string:)),
              url.scheme == "https", url.host == "auth.openai.com" else { return "Couldn't start the ChatGPT sign-in" }
        NSWorkspace.shared.open(url)
        let success = await session.wait(seconds: 600) { message -> Bool? in
            guard message["method"] as? String == "account/login/completed" else { return nil }
            return (message["params"] as? [String: Any])?["success"] as? Bool ?? false
        }
        return success == true ? nil : "Sign-in didn't finish. Try again."
    }
}
