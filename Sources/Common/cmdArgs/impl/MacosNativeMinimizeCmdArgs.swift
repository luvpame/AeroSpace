public struct MacosNativeMinimizeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public static let parser: CmdParser<Self> = .init(
        kind: .macosNativeMinimize,
        help: macos_native_minimize_help_generated,
        flags: [
            "--window-id": windowIdSubArgParser(),
        ],
        posArgs: [],
    )
}
