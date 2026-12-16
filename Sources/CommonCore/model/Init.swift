nonisolated(unsafe) public var _isCli = true
var isCli: Bool { unsafe _isCli }
var isServer: Bool { unsafe !_isCli }

nonisolated(unsafe) public var _isUnitTest: Bool = true
public var isUnitTest: Bool { unsafe _isUnitTest }

nonisolated(unsafe) public var _terminationHandler: TerminationHandler? = nil
public var terminationHandler: TerminationHandler? { unsafe _terminationHandler }

nonisolated(unsafe) public var _runtimeErrorHandler: (any RuntimeErrorHandler)? = nil
public var runtimeErrorHandler: (any RuntimeErrorHandler)? { unsafe _runtimeErrorHandler }

public protocol RuntimeErrorHandler: Sendable {
    var additionalBugPromptDiagnostics: String { get }
    func showMessage(filenameIfConsoleApp: String, title: String, message: String)
}

public protocol TerminationHandler: Sendable {
    @MainActor
    func beforeTermination()
}
