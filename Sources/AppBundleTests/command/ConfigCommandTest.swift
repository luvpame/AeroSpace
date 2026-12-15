@testable import AppBundle
import Common
import Foundation
import HotKey
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ConfigCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        assertNil(parseCommand("config --major-keys").errorOrNil)
        assertNil(parseCommand("config --all-keys").errorOrNil)
        assertNil(parseCommand("config --config-path").errorOrNil)
        assertNil(parseCommand("config --get foo").errorOrNil)
        assertNil(parseCommand("config --get foo --keys").errorOrNil)
        assertNil(parseCommand("config --get foo --json").errorOrNil)
        assertNil(parseCommand("config --get foo --keys --json").errorOrNil)

        assertParseError("config", "Mandatory flag is not specified (--get|--major-keys|--all-keys|--config-path)")
        // --keys/--json alone still trigger the mandatory-flag check first because they don't
        // contribute to the mandatory-flag set.
        assertParseError("config --keys", "Mandatory flag is not specified (--get|--major-keys|--all-keys|--config-path)")
        assertParseError("config --json", "Mandatory flag is not specified (--get|--major-keys|--all-keys|--config-path)")
        assertEquals(parseCommand("config --major-keys --keys").errorOrNil, "--keys flag requires --get flag")
        assertEquals(parseCommand("config --major-keys --json").errorOrNil, "--json flag requires --get flag")

        // Two mandatory flags are mutually exclusive. The collection of conflicting flag names
        // comes from a Set so we can't rely on the order, only the message shape.
        let conflictErr = parseCommand("config --major-keys --all-keys").errorOrNil
        assertTrue(conflictErr?.hasPrefix("Conflicting flags are specified:") == true)
        assertTrue(conflictErr?.contains("--major-keys") == true)
        assertTrue(conflictErr?.contains("--all-keys") == true)
    }

    @Test func testConfigPath() async {
        await assertCommand("config --config-path", exitCode: 0, stdout: [configUrl.absoluteURL.path], stderr: [])
    }

    @Test func testMajorKeys() async {
        config.modes = [
            "main": Mode(bindings: [:]),
            "service": Mode(bindings: [:]),
        ]
        let result = await assertCommand("config --major-keys", exitCode: 0, stderr: [])
        // The whole listing comes back as one stdout entry separated by newlines.
        // Dict iteration order isn't stable, so sort before asserting.
        let lines = (result.stdout.singleOrNil() ?? "").split(separator: "\n").map(String.init).sorted()
        assertEquals(lines, [".", "mode", "mode.main.binding", "mode.service.binding"])
    }

    @Test func testAllKeys() async {
        let command = parseCommand("focus left").cmdOrDie
        let binding = HotkeyBinding(.option, .h, command)
        config.modes = ["main": Mode(bindings: [binding.descriptionWithKeyCode: binding])]

        let result = await assertCommand("config --all-keys", exitCode: 0, stderr: [])
        // Single mode + single binding => dict iteration order doesn't affect the output.
        assertEquals(
            result.stdout,
            [".\nmode\nmode.main\nmode.main.binding\nmode.main.binding.alt-h"],
        )
    }

    @Test func testGetRoot_complexObject_fails() async {
        let result = await assertCommand("config --get .", exitCode: 2, stdout: [])
        assertEquals(
            result.stderr,
            ["Complicated objects can be printed only with --json flag. Alternatively, you can try to inspect keys of the object with --keys flag"],
        )
    }

    @Test func testGetRoot_keys() async {
        config.modes = ["main": Mode(bindings: [:])]
        await assertCommand("config --get . --keys", exitCode: 0, stdout: ["mode"], stderr: [])
    }

    @Test func testGetRoot_json() async {
        config.modes = ["main": Mode(bindings: [:])]
        let expectedMap: ConfigMapValue = .map(["mode": .map(["main": .map(["binding": .map([:])])])])
        let expectedJson = JSONEncoder.aeroSpaceDefault.encodeToString(expectedMap)

        await assertCommand("config --get . --json", exitCode: 0, stdout: [expectedJson], stderr: [])
    }

    @Test func testGetRoot_keysJson() async {
        config.modes = ["main": Mode(bindings: [:])]
        // --keys converts the map into an array of string-scalar keys, which is then JSON-encoded.
        let expected = JSONEncoder.aeroSpaceDefault.encodeToString(
            ConfigMapValue.array([.scalar(.string("mode"))]),
        )

        await assertCommand("config --get . --keys --json", exitCode: 0, stdout: [expected], stderr: [])
    }

    @Test func testGetMode_keys_sortedOutput() async {
        config.modes = [
            "main": Mode(bindings: [:]),
            "service": Mode(bindings: [:]),
        ]
        let result = await assertCommand("config --get mode --keys", exitCode: 0, stderr: [])
        // Plain (non-json) array output is sorted before printing.
        assertEquals(result.stdout, ["main\nservice"])
    }

    @Test func testGetScalar() async {
        let command = parseCommand("focus left").cmdOrDie
        let binding = HotkeyBinding(.option, .h, command)
        config.modes = ["main": Mode(bindings: [binding.descriptionWithKeyCode: binding])]

        await assertCommand("config --get mode.main.binding.alt-h", exitCode: 0, stdout: [command.shellOfCommandsDescription], stderr: [])
    }

    @Test func testGetScalar_keys_fails() async {
        let command = parseCommand("focus left").cmdOrDie
        let binding = HotkeyBinding(.option, .h, command)
        config.modes = ["main": Mode(bindings: [binding.descriptionWithKeyCode: binding])]

        let result = await assertCommand("config --get mode.main.binding.alt-h --keys", exitCode: 2, stdout: [])
        // The error message interpolates the enum directly, yielding the default Swift case repr.
        assertEquals(result.stderr, ["--keys flag cannot be applied to scalar object 'string(\"\(command.shellOfCommandsDescription)\")'"])
    }

    @Test func testGetScalar_dereference_fails() async {
        let command = parseCommand("focus left").cmdOrDie
        let binding = HotkeyBinding(.option, .h, command)
        config.modes = ["main": Mode(bindings: [binding.descriptionWithKeyCode: binding])]

        await assertCommand("config --get mode.main.binding.alt-h.foo", exitCode: 2, stdout: [], stderr: ["Can't dereference scalar value '\(command.shellOfCommandsDescription)'"])
    }

    @Test func testGetMissingKey_fails() async {
        await assertCommand("config --get nonExistent", exitCode: 2, stdout: [], stderr: ["No value at key token 'nonExistent'"])
    }

    @Test func testGetInvalidPath_emptyKey() async {
        await assertCommand("config --get ''", exitCode: 2, stdout: [], stderr: ["Invalid empty key"])
    }

    @Test func testGetInvalidPath_doubleDot() async {
        await assertCommand("config --get a..b", exitCode: 2, stdout: [], stderr: ["Invalid key 'a..b'"])
    }

    @Test func testGetInvalidPath_trailingDot() async {
        await assertCommand("config --get a.", exitCode: 2, stdout: [], stderr: ["Invalid key 'a.'"])
    }

    // The naturally-built configMap (buildConfigMap) never produces arrays, so the array branches
    // of ConfigMapValue.find/dumpAllKeysRecursive are exercised directly here.
    @Test func testFindArrayIndex_success() {
        let arr: ConfigMapValue = .array([.scalar(.string("a")), .scalar(.string("b"))])
        switch arr.find(keyPath: ["1"].slice) {
            case .success(.scalar(.string(let s))): assertEquals(s, "b")
            default: Issue.record(Comment(rawValue: "expected .scalar(.string(\"b\"))"))
        }
    }

    @Test func testFindArrayIndex_outOfBounds() {
        let arr: ConfigMapValue = .array([.scalar(.string("a"))])
        assertFail(arr.find(keyPath: ["5"].slice), "Index out of bounds. Index: 5, Size: 1")
    }

    @Test func testFindArrayIndex_notInt() {
        let arr: ConfigMapValue = .array([.scalar(.string("a"))])
        assertFail(arr.find(keyPath: ["foo"].slice), "Can't convert key token 'foo' to Int")
    }

    @Test func testDumpAllKeys_array() {
        let value: ConfigMapValue = .array([.scalar(.string("a")), .map(["k": .scalar(.int(1))])])
        var result: [String] = []
        value.dumpAllKeysRecursive(path: ".", result: &result)
        assertEquals(result, [".", "0", "1", "1.k"])
    }
}
