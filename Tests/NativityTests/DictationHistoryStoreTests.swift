import XCTest

final class DictationHistoryStoreTests: XCTestCase {
    private func record(_ text: String) -> DictationRecord {
        DictationRecord(text: text, language: "en", app: "Notes", seconds: 2, words: DictationHistoryStore.wordCount(text))
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).json")
    }

    func testNewestComesFirst() {
        let list = DictationHistoryStore.adding(record("second"), to: [record("first")])
        XCTAssertEqual(list.map(\.text), ["second", "first"])
    }

    func testListIsCapped() {
        var list: [DictationRecord] = []
        for i in 0..<(DictationHistoryStore.limit + 25) { list = DictationHistoryStore.adding(record("n\(i)"), to: list) }
        XCTAssertEqual(list.count, DictationHistoryStore.limit)
        XCTAssertEqual(list.first?.text, "n\(DictationHistoryStore.limit + 24)")
    }

    func testWordCount() {
        XCTAssertEqual(DictationHistoryStore.wordCount("one  two\nthree"), 3)
        XCTAssertEqual(DictationHistoryStore.wordCount("   "), 0)
    }

    func testSaveThenLoadRoundTripsAndIsPrivate() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let saved = [record("hello world")]
        DictationHistoryStore.save(saved, to: url)
        XCTAssertEqual(DictationHistoryStore.load(from: url), saved)
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }

    func testMissingOrCorruptFileLoadsEmpty() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(DictationHistoryStore.load(from: url), [])
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(DictationHistoryStore.load(from: url), [])
    }
}
