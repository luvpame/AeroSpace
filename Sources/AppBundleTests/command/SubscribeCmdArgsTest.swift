@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct SubscribeCmdArgsTest {
    @Test func testParseValidEvents() {
        assertSubscribeEvents(["focus-changed", "mode-changed"], [.focusChanged, .modeChanged])
    }

    @Test func testParseAllFlag() {
        assertSubscribeEvents(["--all"], Set(ServerEventType.allCases))
    }

    @Test func testParseUnknownEvent() {
        assertSubscribeFailure(
            ["unknown-event"],
            """
            ERROR: Can't parse 'unknown-event'.
                   Possible values: (focus-changed|focused-monitor-changed|focused-workspace-changed|mode-changed|window-detected|binding-triggered)
            """,
        )
    }

    @Test func testParseDuplicateEvent() {
        assertSubscribeFailure(["focus-changed", "focus-changed"], "ERROR: Duplicate event 'focus-changed'")
    }

    @Test func testParseNoEvents() {
        assertSubscribeFailure([], "Either --all or at least one <event> must be specified")
    }

    @Test func testParseAllWithEventsConflict() {
        assertSubscribeFailure(["--all", "focus-changed"], "--all conflicts with specifying individual events")
    }
}

private func assertSubscribeEvents(_ input: [String], _ expected: Set<ServerEventType>, sourceLocation: SourceLocation = #_sourceLocation) {
    switch parseSubscribeCmdArgs(input) {
        case .cmd(let args): assertEquals(args.events, expected, sourceLocation: sourceLocation)
        case .help, .failure: Issue.record(Comment(rawValue: "Expected success"), sourceLocation: sourceLocation)
    }
}

private func assertSubscribeFailure(_ input: [String], _ expected: String, sourceLocation: SourceLocation = #_sourceLocation) {
    switch parseSubscribeCmdArgs(input) {
        case .cmd, .help: Issue.record(Comment(rawValue: "Expected failure"), sourceLocation: sourceLocation)
        case .failure(let err): assertEquals(err, .init(expected, 2), sourceLocation: sourceLocation)
    }
}
