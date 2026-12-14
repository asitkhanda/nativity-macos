import XCTest

final class IndicRomanTests: XCTestCase {
    func testSupportedLanguages() {
        XCTAssertTrue(IndicRoman.supports("hi"))
        XCTAssertFalse(IndicRoman.supports("en"))
    }

    func testUnsupportedLanguageIsUnchanged() {
        XCTAssertEqual(IndicRoman.convert("hello", language: "en"), "hello")
    }

    func testLatinTextAndDigitsAreLeftAlone() {
        XCTAssertEqual(IndicRoman.convert("hello 123, ok!", language: "hi"), "hello 123, ok!")
    }

    func testDandaBecomesFullStop() {
        XCTAssertTrue(IndicRoman.convert("\u{0928}\u{092E}\u{0938}\u{094D}\u{0924}\u{0947}\u{0964}", language: "hi").hasSuffix("."))
    }

    func testDevanagariDigitsBecomeAsciiDigits() {
        XCTAssertEqual(IndicRoman.convert("\u{0967}\u{0968}\u{0969}", language: "hi"), "123")
    }

    func testBorrowedEnglishWordUsesLexicon() {
        // "स्कूल" is "school" in the lexicon, not a rule-based "skul".
        XCTAssertEqual(IndicRoman.convert("\u{0938}\u{094D}\u{0915}\u{0942}\u{0932}", language: "hi"), "school")
    }

    func testNativeWordBecomesLatinLetters() {
        let out = IndicRoman.convert("\u{0928}\u{092E}\u{0938}\u{094D}\u{0924}\u{0947}", language: "hi")
        XCTAssertFalse(out.isEmpty)
        XCTAssertTrue(out.unicodeScalars.allSatisfy { $0.isASCII }, out)
    }

    func testEveryLanguageWithRulesConvertsWithoutCrashing() {
        for language in IndicRomanConfig.all.keys {
            let sample = String(UnicodeScalar(UInt32(IndicRomanConfig.all[language]!.base + 0x15))!)
            XCTAssertNoThrow(IndicRoman.convert(sample, language: language), language)
        }
    }
}

/// The word lists ship as resources; a missing one would silently turn borrowed English words into rule-based guesses.
final class IndicRomanLexiconResourceTests: XCTestCase {
    func testEveryLanguageHasALexicon() {
        for language in ["hi", "mr", "gu", "pa", "bn", "or", "ta", "te", "kn", "ml"] {
            let bundle = Bundle(for: IndicRomanLexiconResourceTests.self)
            let url = bundle.url(forResource: "lexicon_\(language)", withExtension: "tsv")
            XCTAssertNotNil(url, "lexicon_\(language).tsv is not in the bundle")
            let text = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            XCTAssertGreaterThan(text.split(separator: "\n").count, 1000, language)
            XCTAssertTrue(text.split(separator: "\n").allSatisfy { $0.contains("\t") }, "\(language) has a line without a tab")
        }
    }
}
