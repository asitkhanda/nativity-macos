import Foundation

/// What happens to the words between the speech model and the page: tidy spacing, capitals, spoken "new line", and the
/// person's own dictionary. Nothing is added that was not said.
enum DictationCleanup {
    static func tidy(_ raw: String, language: String, dictionary: [DictionaryEntry]) -> String {
        var text = raw.replacingOccurrences(of: "\\s*\\n+\\s*", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        for entry in dictionary where !entry.heard.trimmingCharacters(in: .whitespaces).isEmpty {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: entry.heard.trimmingCharacters(in: .whitespaces)) + "(?![\\p{L}\\p{N}])"
            text = text.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: entry.write), options: [.regularExpression, .caseInsensitive])
        }

        if language == "en" {
            // The speech models sometimes run "um" into the next word and write it in capitals ("UMI think" for "um I think").
            text = text.replacingOccurrences(of: "\\b(?:UM|UH)(?=I\\b)", with: "", options: .regularExpression)
            for filler in ["um+", "uh+", "uhm+", "erm+", "er", "ah+", "hmm+", "mm+"] {
                // Not next to a hyphen: "uh-huh" is a reply, not a filler.
                text = text.replacingOccurrences(of: "(?i),?\\s*(?<![-\\w])\(filler)(?![-\\w])[,.]?", with: "", options: .regularExpression)
            }
            // "I I think", "to to": a short word said twice in a row.
            text = text.replacingOccurrences(of: "(?i)\\b(\\w{1,2})(\\s+\\1\\b)+", with: "$1", options: .regularExpression)
            // Deterministic restart & hesitation cleanup when the user self-corrects ("clear no is it gonna clear it up", "as a I don't know as a").
            text = collapseEnglishRestarts(text)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew paragraph\\b[.,]?\\s*", with: "\n\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew line\\b[.,]?\\s*", with: "\n", options: .regularExpression)
            // Fix spacing before/after punctuation and standalone lowercase "i" / common contractions.
            text = text.replacingOccurrences(of: "\\s+([,.;!?])", with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(of: "([,;!?])([A-Za-z])", with: "$1 $2", options: .regularExpression)
            // A period needs a space after it only where a sentence ends and the next one starts with a capital ("end.Next"). Not inside
            // "p.m.", "e.g.", "example.com" or "file.txt", where it is part of the word.
            text = text.replacingOccurrences(of: "(?<=\\p{L}{2})\\.(?=\\p{Lu}\\p{Ll})", with: ". ", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?<![\\p{L}.])i(?![\\p{L}]|\\.\\p{L})", with: "I", options: .regularExpression)
            for (wrong, right) in [
                ("i'm", "I'm"), ("i've", "I've"), ("i'll", "I'll"), ("i'd", "I'd"),
                ("dont", "don't"), ("cant", "can't"), ("wont", "won't"), ("didnt", "didn't"),
                ("doesnt", "doesn't"), ("isnt", "isn't"), ("arent", "aren't"), ("wasnt", "wasn't"), ("werent", "weren't"),
            ] {
                text = text.replacingOccurrences(of: "(?i)\\b\(wrong)\\b", with: right, options: .regularExpression)
            }
            text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
            // Capitalize sentence starts after '.', '?', '!', or newline.
            text = capitalizeSentences(text)
        }

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Capital letter at the start, only in scripts that have capitals.
        if let first = text.unicodeScalars.first, first.properties.changesWhenUppercased, first.value < 0x250 {
            text = text.prefix(1).uppercased() + text.dropFirst()
        }
        return text
    }

    /// Short forms whose period does not end a sentence ("Dr. Rao", "Mr. Shah"). "p.m.", "e.g." and "U.S." are found by their shape.
    private static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "vs", "jr", "sr", "st", "prof"]

    /// True when the period at `index` is part of an abbreviation, so the next word does not start a sentence.
    private static func isAbbreviationPeriod(_ chars: [Character], _ index: Int) -> Bool {
        var start = index
        while start > 0, chars[start - 1].isLetter || chars[start - 1] == "." { start -= 1 }
        let token = String(chars[start..<index]).lowercased()
        if abbreviations.contains(token) { return true }
        // Single letters joined by periods: "p.m", "e.g", "i.e", "u.s".
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { $0.count == 1 }
    }

    private static func capitalizeSentences(_ s: String) -> String {
        let chars = Array(s)
        var out = ""
        var capNext = true
        for (i, ch) in chars.enumerated() {
            if capNext && ch.isLetter {
                out.append(contentsOf: String(ch).uppercased())
                capNext = false
            } else {
                out.append(ch)
                if ch == "." {
                    // A sentence ends at a period followed by a space or the end, unless the period belongs to an abbreviation.
                    // "example.com" and "3.5" keep what follows as it is.
                    let atEnd = i + 1 >= chars.count || chars[i + 1].isWhitespace
                    capNext = atEnd && !isAbbreviationPeriod(chars, i)
                } else if ch == "?" || ch == "!" || ch == "\n" {
                    capNext = true
                } else if !ch.isWhitespace {
                    capNext = false
                }
            }
        }
        return out
    }

    private static func collapseEnglishRestarts(_ s: String) -> String {
        var out = s
        // 1. Mid-clause hesitation flanked by a repeated 1-3 word phrase: "as a I don't know as a" -> "as a"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+(?:\\s+[A-Za-z']+){0,2}),?\\s+(?:I don't know|I dont know|you know|I mean|wait|sorry),?\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        // 2. Spoken restart with "no" / "no wait" / "wait no" / "I mean" where the 2-3 word prefix restarts:
        //    e.g. "is it gonna clear no is it gonna clear it up" -> "is it gonna clear it up"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+\\s+[A-Za-z']+)(?:\\s+[A-Za-z']+){1,4},?\\s+(?:no(?:\\s+wait)?|wait\\s+no|I\\s+mean|actually|sorry),?\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        // 3. Adjacent repeated 2-4 word phrases: "we should meet we should meet" -> "we should meet"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+(?:\\s+[A-Za-z']+){1,3})\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        return out
    }
}
