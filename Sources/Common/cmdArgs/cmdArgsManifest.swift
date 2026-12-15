public enum CmdKind: String, CaseIterable, Equatable, Sendable {
    // Sorted

    case balanceSizes = "balance-sizes"
    case close
    case closeAllWindowsButCurrent = "close-all-windows-but-current"
    case config
    case debugWindows = "debug-windows"
    case echo
    case enable
    case eval
    case execAndForget = "exec-and-forget"

    case _false = "false"

    case flattenWorkspaceTree = "flatten-workspace-tree"
    case focus
    case focusBackAndForth = "focus-back-and-forth"
    case focusMonitor = "focus-monitor"
    case fullscreen
    case joinWith = "join-with"
    case layout
    case listApps = "list-apps"
    case listExecEnvVars = "list-exec-env-vars"
    case listModes = "list-modes"
    case listMonitors = "list-monitors"
    case listWindows = "list-windows"
    case listWorkspaces = "list-workspaces"
    case macosNativeFullscreen = "macos-native-fullscreen"
    case macosNativeMinimize = "macos-native-minimize"
    case mode
    case move = "move"
    case moveMouse = "move-mouse"
    case moveNodeToMonitor = "move-node-to-monitor"
    case moveNodeToWorkspace = "move-node-to-workspace"
    case moveWorkspaceToMonitor = "move-workspace-to-monitor"
    case reloadConfig = "reload-config"
    case resize
    case runCallback = "run-callback"
    case split
    case subscribe
    case summonWorkspace = "summon-workspace"
    case swap
    case test
    case testNot = "test-not"
    case triggerBinding = "trigger-binding"

    case _true = "true"

    case volume
    case workspace
    case workspaceBackAndForth = "workspace-back-and-forth"
}

func initSubcommands() -> [String: SubcommandParser] {
    var result: [String: SubcommandParser] = [:]

    func addRaw<T: CmdArgs>(_ kind: CmdKind, _ constructor: @escaping @Sendable () -> T) {
        result[kind.rawValue] = { args in parseSpecificCmdArgs(constructor(), args).map(id) }
    }
    func addParsed<T: CmdArgs>(_ kind: CmdKind, _ parser: @escaping @Sendable (StrArrSlice) -> ParsedCmd<T>) {
        result[kind.rawValue] = { args in parser(args).map(id) }
    }
    func addAlias<T: CmdArgs>(_ alias: String, _ parser: @escaping @Sendable (StrArrSlice) -> ParsedCmd<T>) {
        result[alias] = { args in parser(args).map(id) }
    }

    addRaw(.balanceSizes, BalanceSizesCmdArgs.init)
    addRaw(.close, CloseCmdArgs.init)
    addRaw(.closeAllWindowsButCurrent, CloseAllWindowsButCurrentCmdArgs.init)
    addParsed(.config, parseConfigCmdArgs)
    addRaw(.debugWindows, DebugWindowsCmdArgs.init)
    addRaw(.echo, EchoCmdArgs.init)
    addParsed(.enable, parseEnableCmdArgs)
    addRaw(.eval, EvalCmdArgs.init)
    addRaw(._false, FalseCmdArgs.init)
    addRaw(.flattenWorkspaceTree, FlattenWorkspaceTreeCmdArgs.init)
    addParsed(.focus, parseFocusCmdArgs)
    addRaw(.focusBackAndForth, FocusBackAndForthCmdArgs.init)
    addParsed(.focusMonitor, parseFocusMonitorCmdArgs)
    addParsed(.fullscreen, parseFullscreenCmdArgs)
    addRaw(.joinWith, JoinWithCmdArgs.init)
    addParsed(.layout, parseLayoutCmdArgs)
    addParsed(.listApps, parseListAppsCmdArgs)
    addRaw(.listExecEnvVars, ListExecEnvVarsCmdArgs.init)
    addParsed(.listModes, parseListModesCmdArgs)
    addParsed(.listMonitors, parseListMonitorsCmdArgs)
    addParsed(.listWindows, parseListWindowsCmdArgs)
    addParsed(.listWorkspaces, parseListWorkspacesCmdArgs)
    addParsed(.macosNativeFullscreen, parseMacosNativeFullscreenCmdArgs)
    addRaw(.macosNativeMinimize, MacosNativeMinimizeCmdArgs.init)
    addRaw(.mode, ModeCmdArgs.init)
    addParsed(.move, parseMoveCmdArgs)
    addAlias("move-through", parseMoveCmdArgs) // deprecated
    addParsed(.moveMouse, parseMoveMouseCmdArgs)
    addParsed(.moveNodeToMonitor, parseMoveNodeToMonitorCmdArgs)
    addParsed(.moveNodeToWorkspace, parseMoveNodeToWorkspaceCmdArgs)
    addParsed(.moveWorkspaceToMonitor, parseWorkspaceToMonitorCmdArgs)
    result["move-workspace-to-display"] = { args in parseSpecificCmdArgs(MoveWorkspaceToMonitorCmdArgs(), args).map(id) } // deprecated
    addRaw(.reloadConfig, ReloadConfigCmdArgs.init)
    addParsed(.resize, parseResizeCmdArgs)
    addParsed(.runCallback, parseRunCallbackCmdArgs)
    addParsed(.split, parseSplitCmdArgs)
    addParsed(.subscribe, parseSubscribeCmdArgs)
    addRaw(.summonWorkspace, SummonWorkspaceCmdArgs.init)
    addParsed(.swap, parseSwapCmdArgs)
    addParsed(.test, parseTestCmdArgs)
    addParsed(.testNot, parseTestNotCmdArgs)
    addParsed(.triggerBinding, parseTriggerBindingCmdArgs)
    addRaw(._true, TrueCmdArgs.init)
    addRaw(.volume, VolumeCmdArgs.init)
    addParsed(.workspace, parseWorkspaceCmdArgs)
    addRaw(.workspaceBackAndForth, WorkspaceBackAndForthCmdArgs.init)

    return result
}
