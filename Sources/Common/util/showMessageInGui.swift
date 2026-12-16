import AppKit
import CommonCore
import Foundation

public func installCommonRuntimeErrorHandler() {
    unsafe _runtimeErrorHandler = ServerRuntimeErrorHandler()
}

private struct ServerRuntimeErrorHandler: RuntimeErrorHandler {
    var additionalBugPromptDiagnostics: String {
        [
            "refreshSessionEvent: \(refreshSessionEvent.prettyDescription)",
            "axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken.prettyDescription)",
            "Monitor count: \(NSScreen.screens.count)",
            "Displays have separate spaces: \(NSScreen.screensHaveSeparateSpaces)",
            "experimentalNativeTabs: \(experimentalNativeTabs)",
        ]
            .map { "        " + $0 }
            .joined(separator: "\n")
    }

    func showMessage(filenameIfConsoleApp: String, title: String, message: String) {
        let titleAndMessage = "##### \(title) #####\n\n" + message
        let cachesDir = URL(filePath: "/tmp/bobko.aerospace/")
        Result { try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true) }.getOrDie()
        let file = cachesDir.appending(component: filenameIfConsoleApp)
        Result { try (titleAndMessage + "\n").write(to: file, atomically: true, encoding: .utf8) }.getOrDie()

        file.absoluteURL.open(with: URL(filePath: "/System/Applications/Utilities/Console.app"))
    }
}
