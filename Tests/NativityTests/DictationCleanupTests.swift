import XCTest

final class DictationCleanupTests: XCTestCase {
    private func tidy(_ s: String, language: String = "en", dictionary: [DictionaryEntry] = []) -> String {
        DictationCleanup.tidy(s, language: language, dictionary: dictionary)
    }

    func testCapitalisesFirstLetter() {
        XCTAssertEqual(tidy("hello world"), "Hello world")
    }

    func testRemovesFillers() {
        XCTAssertEqual(tidy("so um I think uh we should go"), "So I think we should go")
    }

    func testKeepsUhHuh() {
        XCTAssertTrue(tidy("uh-huh that works").lowercased().contains("uh-huh"))
    }

    func testStandaloneIBecomesCapital() {
        XCTAssertEqual(tidy("then i left"), "Then I left")
    }

    func testContractions() {
        XCTAssertEqual(tidy("i dont know"), "I don't know")
    }

    func testNewLineAndParagraphCommands() {
        XCTAssertEqual(tidy("first line new line second line"), "First line\nSecond line")
        XCTAssertEqual(tidy("one new paragraph two"), "One\n\nTwo")
    }

    func testSpacingBeforePunctuation() {
        XCTAssertEqual(tidy("hello , world ."), "Hello, world.")
    }

    func testCapitalisesAfterSentenceEnd() {
        XCTAssertEqual(tidy("it works. next step"), "It works. Next step")
    }

    func testAbbreviationDoesNotStartSentence() {
        XCTAssertEqual(tidy("ask Dr. rao about it"), "Ask Dr. rao about it")
    }

    func testStutterIsCollapsed() {
        XCTAssertEqual(tidy("I I think so"), "I think so")
    }

    func testRepeatedPhraseIsCollapsed() {
        XCTAssertEqual(tidy("we should meet we should meet on friday"), "We should meet on friday")
    }

    func testDictionaryReplacesWholeWordsOnly() {
        let dictionary = [DictionaryEntry(heard: "nativity", write: "Nativity")]
        XCTAssertEqual(tidy("open nativity now", dictionary: dictionary), "Open Nativity now")
        XCTAssertEqual(tidy("nativityx stays", dictionary: dictionary), "Nativityx stays")
    }

    func testDictionaryIsCaseInsensitiveAndIgnoresBlankEntries() {
        let dictionary = [DictionaryEntry(heard: "  ", write: "X"), DictionaryEntry(heard: "kubernetes", write: "Kubernetes")]
        XCTAssertEqual(tidy("deploy KUBERNETES today", dictionary: dictionary), "Deploy Kubernetes today")
    }

    func testDictionaryReplacementIsLiteral() {
        let dictionary = [DictionaryEntry(heard: "price", write: "$1 \\0")]
        XCTAssertEqual(tidy("the price", dictionary: dictionary), "The $1 \\0")
    }

    func testNonEnglishSkipsEnglishRules() {
        XCTAssertEqual(tidy("um i dont", language: "hi"), "Um i dont")
    }

    func testEmptyInput() {
        XCTAssertEqual(tidy("   \n  "), "")
    }
}
