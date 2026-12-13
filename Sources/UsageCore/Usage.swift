import Foundation

/// One rate-limit window, e.g. the rolling 5-hour session or the weekly limit.
public struct UsageWindow: Equatable, Identifiable {
    public let label: String
    public let percent: Double
    public let resetsAt: Date?
    public var id: String { label }
    /// 90% or more, going by the rounded number people see.
    public var isNearLimit: Bool { percent.rounded() >= 90 }

    public init(label: String, percent: Double, resetsAt: Date?) {
        self.label = label
        self.percent = min(max(percent, 0), 100)
        self.resetsAt = resetsAt
    }
}

public enum UsageParseError: Error { case unexpectedFormat }

public enum UsageParser {
    /// Claude Code's `rate_limits`: `{"five_hour": {"utilization": 42.0, "resets_at": "…"}, "seven_day": {…}}`
    public static func claude(_ limits: [String: Any]) throws -> [UsageWindow] {
        // A renamed format must surface as an error, not as "no usage".
        guard limits.keys.contains("five_hour") || limits.keys.contains("seven_day") else {
            throw UsageParseError.unexpectedFormat
        }
        return try [("five_hour", "5-hour"), ("seven_day", "Weekly")].compactMap { key, label in
            guard let window = limits[key] as? [String: Any] else { return nil }
            guard let used = number(window["utilization"]) ?? number(window["used_percentage"]) else {
                throw UsageParseError.unexpectedFormat
            }
            return UsageWindow(label: label, percent: used, resetsAt: date(window["resets_at"]))
        }
    }

    /// Codex's `account/rateLimits/read`:
    /// `{"rateLimits": {"primary": {"usedPercent": 20, "windowDurationMins": 300, "resetsAt": 1738300000}, "secondary": {…}}}`
    public static func chatGPT(_ result: [String: Any]) throws -> [UsageWindow] {
        guard let limits = result["rateLimits"] as? [String: Any],
              limits.keys.contains("primary") || limits.keys.contains("secondary") else {
            throw UsageParseError.unexpectedFormat
        }
        return try ["primary", "secondary"].compactMap { key in
            guard let window = limits[key] as? [String: Any] else { return nil }
            guard let used = number(window["usedPercent"]) else { throw UsageParseError.unexpectedFormat }
            return UsageWindow(
                label: label(seconds: number(window["windowDurationMins"]).map { $0 * 60 }, isPrimary: key == "primary"),
                percent: used, resetsAt: date(window["resetsAt"]))
        }
    }

    static func label(seconds: Double?, isPrimary: Bool) -> String {
        guard let seconds, seconds > 0 else { return isPrimary ? "Current" : "Longer term" }
        let hours = Int((seconds / 3600).rounded())
        if hours < 24 { return "\(max(hours, 1))-hour" }
        let days = Int((seconds / 86400).rounded())
        switch days {
        case 1: return "Daily"
        case 7: return "Weekly"
        case 28...31: return "Monthly"
        default: return "\(days)-day"
        }
    }

    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }

    /// Accepts Unix seconds or an ISO 8601 string.
    private static func date(_ value: Any?) -> Date? {
        if let seconds = number(value) { return Date(timeIntervalSince1970: seconds) }
        guard let text = value as? String else { return nil }
        // Timestamps arrive with or without (micro)seconds fractions; drop them.
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }
}
