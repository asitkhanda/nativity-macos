import CryptoKit
import Foundation

/// What the manifest at the mirror (`packs.json`) says about the packs: each pack's files, with sizes and SHA-256 checksums.
/// The list is trusted only through its Ed25519 signature (`packs.json.sig`), the same key and check as the iOS app (ported from its NativityKit).
struct PackManifest: Decodable {
    struct File: Decodable {
        let path: String; let size: Int64; let sha256: String
        init(path: String, size: Int64, sha256: String) { self.path = path; self.size = size; self.sha256 = sha256 }
    }
    struct Pack: Decodable {
        let title: String; let version: Int; let sizeBytes: Int64; let files: [File]
        init(title: String, version: Int, sizeBytes: Int64, files: [File]) {
            self.title = title; self.version = version; self.sizeBytes = sizeBytes; self.files = files
        }
    }
    let packs: [String: Pack]

    enum VerificationError: Error { case unsigned }

    /// The keys whose signature is accepted on the pack list (Ed25519, raw 32 bytes in hex). A second key can be added here to rotate.
    static let trustedKeys = ["2714061a07d540118f8e3c7f5eb7de42f8fa0ecb00a54cd17d8434a642416462"]

    /// Checks `packs.json` against its signature (base64 text) with the trusted keys, then reads it. Nothing is read from an unsigned
    /// or altered list.
    static func verified(data: Data, signature: Data, trustedKeys: [String] = PackManifest.trustedKeys) throws -> PackManifest {
        guard let raw = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
              trustedKeys.contains(where: { hex in
                  guard let keyData = Data(hexString: hex), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { return false }
                  return key.isValidSignature(raw, for: data)
              }) else { throw VerificationError.unsigned }
        return try JSONDecoder().decode(PackManifest.self, from: data)
    }
}

extension PackManifest.Pack {
    /// The manifest comes from the network, so nothing in it is trusted to name a place on the phone: every file must be a plain relative
    /// path inside the pack (no "..", no leading slash, no hidden names), have a real SHA-256, and a sane size.
    var isSafe: Bool {
        guard !files.isEmpty, files.count <= 400, sizeBytes > 0, sizeBytes <= 4_000_000_000 else { return false }
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        var seen = Set<String>()
        for f in files {
            let parts = f.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !f.path.isEmpty, f.path.count <= 200, !f.path.hasPrefix("/"), !f.path.contains("\\"), !f.path.contains("\0"),
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }),
                  f.size > 0, f.size <= 2_000_000_000,
                  f.sha256.count == 64, f.sha256.unicodeScalars.allSatisfy({ hex.contains($0) }),
                  seen.insert(f.path).inserted else { return false }
        }
        return true
    }
}

private extension Data {
    /// Bytes from a hex string; nil when it is not one.
    init?(hexString: String) {
        guard hexString.count % 2 == 0 else { return nil }
        var bytes = [UInt8](); var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            guard let b = UInt8(hexString[index..<next], radix: 16) else { return nil }
            bytes.append(b); index = next
        }
        self.init(bytes)
    }
}
