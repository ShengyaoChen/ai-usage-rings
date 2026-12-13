import XCTest
@testable import UsageCore

final class UsageParserTests: XCTestCase {
    private func object(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    func testClaude() throws {
        let w = try UsageParser.claude(object(#"{"five_hour":{"utilization":42.0,"resets_at":"2026-01-22T09:00:00.123456+00:00"},"seven_day":{"utilization":7,"resets_at":"2026-01-25T09:00:00Z"},"seven_day_opus":null}"#))
        XCTAssertEqual(w.map(\.label), ["5-hour", "Weekly"])
        XCTAssertEqual(w.map(\.percent), [42, 7])
        XCTAssertEqual(w[0].resetsAt, ISO8601DateFormatter().date(from: "2026-01-22T09:00:00Z"))
        XCTAssertNotNil(w[1].resetsAt)
    }

    func testClaudeNullWindowAndReset() throws {
        let w = try UsageParser.claude(object(#"{"five_hour":{"utilization":0,"resets_at":null},"seven_day":null}"#))
        XCTAssertEqual(w, [UsageWindow(label: "5-hour", percent: 0, resetsAt: nil)])
    }

    func testChatGPT() throws {
        let w = try UsageParser.chatGPT(object(#"{"rateLimits":{"primary":{"usedPercent":20,"windowDurationMins":300,"resetsAt":1797144004},"secondary":{"usedPercent":1,"windowDurationMins":10080,"resetsAt":1797730804}}}"#))
        XCTAssertEqual(w.map(\.label), ["5-hour", "Weekly"])
        XCTAssertEqual(w.map(\.percent), [20, 1], "1 means 1%, not 100%")
        XCTAssertEqual(w[0].resetsAt, Date(timeIntervalSince1970: 1797144004))
    }

    func testChatGPTMissingWindow() throws {
        let w = try UsageParser.chatGPT(object(#"{"rateLimits":{"primary":null,"secondary":{"usedPercent":130,"windowDurationMins":10080,"resetsAt":null}}}"#))
        XCTAssertEqual(w, [UsageWindow(label: "Weekly", percent: 100, resetsAt: nil)])
    }

    func testChangedFormatIsAnError() throws {
        XCTAssertThrowsError(try UsageParser.claude(object(#"{"limits":[]}"#)))
        XCTAssertThrowsError(try UsageParser.claude(object(#"{"five_hour":{"used":3}}"#)))
        XCTAssertThrowsError(try UsageParser.chatGPT([:]))
        XCTAssertThrowsError(try UsageParser.chatGPT(object(#"{"rateLimits":{"windows":[]}}"#)))
    }

    func testNearLimitFollowsTheRoundedNumber() {
        func isNear(_ percent: Double) -> Bool { UsageWindow(label: "5-hour", percent: percent, resetsAt: nil).isNearLimit }
        XCTAssertFalse(isNear(89.4))
        XCTAssertTrue(isNear(89.5))
        XCTAssertTrue(isNear(100))
    }
}
