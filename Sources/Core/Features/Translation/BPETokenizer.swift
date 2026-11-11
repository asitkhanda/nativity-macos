import Foundation

/// Byte-pair-encoding tokenizer reading the Hugging Face `tokenizers` JSON that ships with the IndicTrans2 ONNX bundle.
/// The pipeline matches the JSON: normalise, split on added tokens (the language tags), prepend and mark word starts with "▁",
/// merge by rank, add `</s>`. Normalisation uses Unicode NFKC where the original uses SentencePiece's own table, a close match
/// that the harness checks token by token.
final class BPETokenizer {
    private let vocab: [String: Int]
    private let idToToken: [String]
    private let mergeRank: [UInt64: Int]            // (left id, right id) -> rank
    private let tokenIdByString: [String: Int]
    private let added: [String: Int]                 // special and language-tag tokens, matched in raw text
    private let unk: Int
    private let specialIds: Set<Int>

    struct Failure: Error { let message: String }

    init(jsonURL: URL) throws {
        let data = try Data(contentsOf: jsonURL, options: .mappedIfSafe)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let model = root["model"] as? [String: Any],
              let vocabAny = model["vocab"] as? [String: Int],
              let merges = model["merges"] as? [Any] else { throw Failure(message: "tokenizer JSON not understood") }
        vocab = vocabAny
        var inverse = [String](repeating: "", count: (vocabAny.values.max() ?? 0) + 1)
        for (t, i) in vocabAny { inverse[i] = t }
        idToToken = inverse
        tokenIdByString = vocabAny
        var rank: [UInt64: Int] = [:]
        rank.reserveCapacity(merges.count)
        for (r, m) in merges.enumerated() {
            let pair: [String]
            if let p = m as? [String] { pair = p }
            else if let s = m as? String { pair = s.components(separatedBy: " ") }
            else { continue }
            guard pair.count == 2, let l = vocabAny[pair[0]], let rr = vocabAny[pair[1]] else { continue }
            rank[UInt64(l) << 32 | UInt64(rr)] = r
        }
        mergeRank = rank
        var addedTokens: [String: Int] = [:], specials = Set<Int>()
        for t in (root["added_tokens"] as? [[String: Any]]) ?? [] {
            if let c = t["content"] as? String, let id = t["id"] as? Int {
                addedTokens[c] = id
                if t["special"] as? Bool == true { specials.insert(id) }
            }
        }
        added = addedTokens
        specialIds = specials
        let unkToken = (model["unk_token"] as? String) ?? "<unk>"
        unk = addedTokens[unkToken] ?? vocabAny[unkToken] ?? 3
    }

    // MARK: Encoding

    func encode(_ text: String, addEnd: Bool = true) -> [Int] {
        var ids: [Int] = []
        // Split around added tokens so the language tags become single ids.
        var rest = Substring(text)
        let tags = added.keys.filter { $0.count > 3 && !$0.hasPrefix("<") }.sorted { $0.count > $1.count }
        while !rest.isEmpty {
            var hit: (range: Range<Substring.Index>, id: Int)?
            for tag in tags {
                if let r = rest.range(of: tag), hit == nil || r.lowerBound < hit!.range.lowerBound { hit = (r, added[tag]!) }
            }
            guard let h = hit else { ids += encodePiece(String(rest)); break }
            let before = rest[rest.startIndex..<h.range.lowerBound]
            if !before.isEmpty { ids += encodePiece(String(before)) }
            ids.append(h.id)
            rest = rest[h.range.upperBound...]
        }
        if addEnd { ids.append(2) }
        return ids
    }

    private func encodePiece(_ raw: String) -> [Int] {
        var s = raw.precomposedStringWithCompatibilityMapping
        while s.hasSuffix(" ") { s.removeLast() }                       // Strip (right side only)
        s = s.replacingOccurrences(of: " {2,}", with: "▁", options: .regularExpression)
        if s.isEmpty { return [] }
        // Metaspace: a marker at the start, then in place of every space; each marker begins a new word.
        var marked = s.replacingOccurrences(of: " ", with: "▁")
        if !marked.hasPrefix("▁") { marked = "▁" + marked }
        var words: [String] = []
        var current = ""
        for ch in marked {
            if ch == "▁", !current.isEmpty { words.append(current); current = "" }
            current.append(ch)
        }
        if !current.isEmpty { words.append(current) }
        return words.flatMap(bpe)
    }

    private func bpe(_ word: String) -> [Int] {
        var parts: [Int] = []
        var unknownRun = false
        for ch in word.unicodeScalars {
            if let id = vocab[String(ch)] { parts.append(id); unknownRun = false }
            else if !unknownRun { parts.append(unk); unknownRun = true }   // fuse_unk
        }
        while parts.count > 1 {
            var best = Int.max, at = -1
            for i in 0..<(parts.count - 1) {
                if let r = mergeRank[UInt64(parts[i]) << 32 | UInt64(parts[i + 1])], r < best { best = r; at = i }
            }
            if at < 0 { break }
            guard let merged = vocab[idToToken[parts[at]] + idToToken[parts[at + 1]]] else { break }
            parts.replaceSubrange(at...(at + 1), with: [merged])
        }
        return parts
    }

    // MARK: Decoding

    func decode(_ ids: [Int], skipSpecial: Bool = true) -> String {
        var s = ""
        for id in ids where id >= 0 && id < idToToken.count {
            if skipSpecial, specialIds.contains(id) { continue }
            s += idToToken[id]
        }
        s = s.replacingOccurrences(of: "▁", with: " ", options: .literal)
        return s.hasPrefix(" ") ? String(s.dropFirst()) : s
    }
}
