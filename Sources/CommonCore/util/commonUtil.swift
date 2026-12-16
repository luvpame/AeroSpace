import Darwin
import Foundation

public let socketPath = "/tmp/\(aeroSpaceAppId)-\(unixUserName).sock"
public let unixUserName = NSUserName()
public let mainModeId = "main"

@TaskLocal
private var recursionDetectorDuringTermination = false

public func bugPrompt(_ __message: String = "", isDie: Bool = false, fileId: MyFileId = #myFileId) -> String {
    let _message = __message.contains("\n") ? "\n" + __message.prefixLines(with: "    ") : __message
    let thread = Thread.current
    return """
        Please report to:
            https://github.com/nikitabobko/AeroSpace/discussions/categories/potential-bugs
            Please describe what you did to trigger this error

        Message: \(_message)
        Version: \(aeroSpaceAppVersion)
        Git hash: \(gitHash)
        Date: \(Date.now)
        Thread name: \(thread.name.prettyDescription)
        Is main thread: \(thread.isMainThread)
        macOS version: \(ProcessInfo().operatingSystemVersionString)
        Coordinate: \(fileId.file):\(fileId.line):\(fileId.column) \(fileId.function)
        recursionDetectorDuringTermination: \(recursionDetectorDuringTermination)
        cli: \(isCli)
        die: \(isDie)\(runtimeErrorHandler.map { "\n" + $0.additionalBugPromptDiagnostics } ?? "")

        Stacktrace:
        \(getStringStacktrace())
        """
}

public func dieT<T>(_ __message: String = "", fileId: MyFileId = #myFileId) -> T {
    let message = bugPrompt(__message, isDie: true, fileId: fileId)
    if !isUnitTest && isServer {
        runtimeErrorHandler?.showMessage(
            filenameIfConsoleApp: recursionDetectorDuringTermination
                ? "aerospace-runtime-error-recursion.txt"
                : "aerospace-runtime-error.txt",
            title: "AeroSpace Runtime Error",
            message: message,
        )
    }
    if let terminationHandler, !recursionDetectorDuringTermination {
        MainActor.runSync {
            $recursionDetectorDuringTermination.withValue(true) {
                terminationHandler.beforeTermination()
            }
        }
    }
    fatalError("\n" + message, file: fileId.file, line: fileId.line)
}

extension MainActor {
    static func runSync(block: @escaping @MainActor () -> ()) {
        switch Thread.isMainThread {
            case true: MainActor.assumeIsolated(block)
            case false: DispatchQueue.main.asyncAndWait { block() }
        }
    }
}

public func getStringStacktrace() -> String { Thread.callStackSymbols.joined(separator: "\n") }

@inlinable public func die(_ message: String = "", fileId: MyFileId = #myFileId) -> Never {
    dieT(message, fileId: fileId)
}

public func check(_ condition: Bool, _ message: @autoclosure () -> String = "", fileId: MyFileId = #myFileId) {
    if !condition {
        die(message(), fileId: fileId)
    }
}

extension CaseIterable where Self: RawRepresentable, RawValue == String {
    public static var cliArgsCases: [String] { allCases.map(\.rawValue) }
    public static var unionLiteral: String { cliArgsCases.joinedCliArgs }
}

extension [String] {
    public var joinedCliArgs: String { "(" + self.joined(separator: "|") + ")" }
}

extension Int {
    public func toDouble() -> Double { Double(self) }
}

extension String {
    public func removePrefix(_ prefix: String) -> String {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self
    }

    public func prependLines(_ prefix: String) -> String {
        split(separator: "\n").map { prefix + $0 }.joined(separator: "\n")
    }
}

extension Bool {
    /// Implication
    /// | a     | b     | a.implies(b) |
    /// |-------|-------|--------------|
    /// | false | false | true         |
    /// | false | true  | true         |
    /// | true  | false | false        |
    /// | true  | true  | true         |
    public func implies(_ mustHold: @autoclosure () -> Bool) -> Bool { !self || mustHold() }
}

public func eprint(_ msg: String) {
    unsafe fputs(msg + "\n", stderr)
}

public func exit(_ exitCode: Int32, out: String? = nil, err: String? = nil) -> Never {
    exitT(exitCode, out: out, err: err)
}

public func exitT<T>(_ exitCode: Int32, out: String? = nil, err: String? = nil) -> T {
    if let out { print(out) }
    if let err { eprint(err) }
    exit(exitCode)
}

/// 'id' stands for 'identity'. It's a common name in functional programming
public func id<T>(_ t: T) -> T { t }

public func noAwait(_ block: () -> ()) { block() }

@inlinable public func zipIfCountsAreEqual<C1, C2>(_ c1: C1, _ c2: C2) -> Zip2Sequence<C1, C2>? where C1: Collection, C2: Collection {
    switch c1.count == c2.count {
        case true: zip(c1, c2)
        case false: nil
    }
}

@inlinable public func checkCancellation(_ cm: CancellationMode) throws(CancellationError) {
    if cm == .cancellable && Task.isCancelled {
        throw CancellationError()
    }
}

public enum CancellationMode: Equatable, Sendable {
    case cancellable
    case nonCancellable
}
