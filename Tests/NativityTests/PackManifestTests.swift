import CryptoKit
import XCTest

final class PackManifestTests: XCTestCase {
    private let json = Data(#"{"schema":1,"packs":{"cohere":{"title":"English speech model","version":1,"sizeBytes":10,"files":[{"path":"A.mlmodelc/weights/weight.bin","size":10,"sha256":"\#(String(repeating: "a", count: 64))"}]}}}"#.utf8)

    private func sign(_ data: Data, with key: Curve25519.Signing.PrivateKey) -> Data {
        Data(try! key.signature(for: data).base64EncodedString().utf8)
    }
    private func hex(_ key: Curve25519.Signing.PrivateKey) -> String { key.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined() }

    func testASignedListIsRead() throws {
        let key = Curve25519.Signing.PrivateKey()
        let m = try PackManifest.verified(data: json, signature: sign(json, with: key), trustedKeys: [hex(key)])
        XCTAssertEqual(m.packs["cohere"]?.files.count, 1)
        XCTAssertTrue(m.packs["cohere"]!.isSafe)
    }

    func testAnAlteredListIsRefused() {
        let key = Curve25519.Signing.PrivateKey()
        let signature = sign(json, with: key)
        var altered = json; altered.append(contentsOf: Data(" ".utf8))
        XCTAssertThrowsError(try PackManifest.verified(data: altered, signature: signature, trustedKeys: [hex(key)]))
    }

    func testAListSignedByAnotherKeyOrNotSignedIsRefused() {
        let trusted = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        XCTAssertThrowsError(try PackManifest.verified(data: json, signature: sign(json, with: other), trustedKeys: [hex(trusted)]))
        XCTAssertThrowsError(try PackManifest.verified(data: json, signature: Data("not base64!".utf8), trustedKeys: [hex(trusted)]))
        XCTAssertThrowsError(try PackManifest.verified(data: json, signature: Data(), trustedKeys: [hex(trusted)]))
    }

    func testUnsafePathsAreRefused() {
        func pack(_ path: String) -> PackManifest.Pack {
            PackManifest.Pack(title: "t", version: 1, sizeBytes: 10, files: [.init(path: path, size: 10, sha256: String(repeating: "a", count: 64))])
        }
        XCTAssertTrue(pack("A.mlmodelc/model.mil").isSafe)
        for bad in ["../x", "/etc/passwd", "A/../../x", ".hidden", "a\\b", ""] { XCTAssertFalse(pack(bad).isSafe, bad) }
    }

    func testTheLiveManifestInThisRepoIsSafeAndHasTheDefaultPacks() throws {
        // packs.json sits next to the Mac project in the mirror folder; skip where the repo is not laid out that way.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("model-mirror/packs.json")
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("model-mirror/packs.json is not next to this project") }
        let m = try JSONDecoder().decode(PackManifest.self, from: data)
        for id in ["cohere", "writer"] {
            let p = try XCTUnwrap(m.packs[id], id)
            XCTAssertTrue(p.isSafe, id)
            XCTAssertEqual(p.files.reduce(0) { $0 + $1.size }, p.sizeBytes, id)
        }
        // Everything Cohere Nano needs to count as installed is in the pack (as a file, or as a folder of files).
        let paths = try XCTUnwrap(m.packs["cohere"]).files.map(\.path)
        for required in CohereNano.requiredFiles {
            XCTAssertTrue(paths.contains { $0 == required || $0.hasPrefix(required + "/") }, "the cohere pack has no \(required)")
        }
    }
}
