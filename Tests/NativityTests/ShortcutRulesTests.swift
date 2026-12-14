import XCTest

final class ShortcutRulesTests: XCTestCase {
    private let command = CustomShortcut.command
    private let option = CustomShortcut.option
    private let control = CustomShortcut.control

    func testEscapeIsRejected() {
        XCTAssertNotNil(ShortcutRules.problem(for: CustomShortcut(keyCode: 53, modifiers: control | option, key: "Esc")))
    }

    func testEditingKeysAreRejected() {
        for code: UInt16 in [48, 36, 76, 51, 117] {
            XCTAssertNotNil(ShortcutRules.problem(for: CustomShortcut(keyCode: code, modifiers: control | option, key: "x")), "key \(code)")
        }
    }

    func testSingleModifierLetterShortcutIsRejected() {
        XCTAssertNotNil(ShortcutRules.problem(for: CustomShortcut(keyCode: 2, modifiers: option, key: "D")))
    }

    func testBareLowFunctionKeyIsRejected() {
        XCTAssertNotNil(ShortcutRules.problem(for: CustomShortcut(keyCode: 122, modifiers: 0, key: "F1")))
    }

    func testBareHighFunctionKeyIsAllowed() {
        XCTAssertNil(ShortcutRules.problem(for: CustomShortcut(keyCode: 105, modifiers: 0, key: "F13")))
    }

    func testBuiltInSystemShortcutIsRejected() {
        // ⌃⌘Q locks the screen.
        XCTAssertNotNil(ShortcutRules.problem(for: CustomShortcut(keyCode: 12, modifiers: command | control, key: "Q")))
    }

    func testNames() {
        XCTAssertEqual(ShortcutRules.name(keyCode: 122, characters: nil), "F1")
        XCTAssertEqual(ShortcutRules.name(keyCode: 49, characters: " "), "Space")
        XCTAssertEqual(ShortcutRules.name(keyCode: 2, characters: "d"), "D")
        XCTAssertEqual(ShortcutRules.name(keyCode: 200, characters: nil), "Key 200")
    }

    func testModifierSymbolsAreInMacOrder() {
        XCTAssertEqual(CustomShortcut.symbols(command | option | control), "⌃⌥⌘")
    }
}
