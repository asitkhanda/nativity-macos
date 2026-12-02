import Foundation

/// The other direction: English text prepared for IndicTrans2, and the model's output turned back into the target language's
/// own writing system. Ported from the same toolkit as `IndicText` (IndicProcessor, sacremoses' Moses tokenizer, indic-nlp).
extension IndicText {

    /// Prepares an English sentence for the model: tags for the target language, and the text split the way the model was trained.
    static func preprocessEnglish(_ sentence: String, targetFlores: String) -> (text: String, placeholders: [(String, String)]) {
        var s = punctuationNormalised(sentence)
        var mapped = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if let d = digitMap[u.value], let r = Unicode.Scalar(d) { mapped.append(r) } else { mapped.append(u) }
        }
        s = String(mapped)
        let wrapped = wrapPlaceholders(s)
        let tokens = MosesEnglish.tokenize(MosesEnglish.normalize(wrapped.text.trimmingCharacters(in: .whitespacesAndNewlines)))
        let joined = tokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return ("eng_Latn \(targetFlores) \(joined)", wrapped.map)
    }

    /// Turns the model's output (in the shared Devanagari-based form) into text in the target language's script.
    static func postprocessIndic(_ raw: String, targetFlores: String, placeholders: [(String, String)]) -> String {
        var s = raw
        let parts = targetFlores.split(separator: "_")
        let lang = String(parts.first ?? ""), script = String(parts.last ?? "")
        if script == "Arab" || script == "Aran" {
            s = s.replacingOccurrences(of: " ؟", with: "؟", options: .literal).replacingOccurrences(of: " ۔", with: "۔", options: .literal)
                .replacingOccurrences(of: " ،", with: "،", options: .literal).replacingOccurrences(of: "ٮ۪", with: "ؠ", options: .literal)
        }
        for (k, v) in placeholders { s = s.replacingOccurrences(of: k, with: v, options: .literal) }
        let iso = isoCode(targetFlores)
        var out = UnicodeTransliterator.transliterate(s, from: "hi", to: iso)
        if lang == "ory" { out = out.replacingOccurrences(of: "ଯ଼", with: "ୟ", options: .literal) }
        return IndicDetokenizer.detokenize(out)
    }
}

// MARK: - Indic detokenizer (indic-nlp trivial_detokenize)

enum IndicDetokenizer {
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let numSeq = regex("([0-9]+ [,.:/] )+[0-9]+")
    private static let leftAttach = regex("[ ]([!%)\\]},.:;>?\\u0964\\u0965])")
    private static let rightAttach = regex("([#$(\\[{<@])[ ]")
    private static let bothAttach = regex("[ ]([-/\\\\])[ ]")

    static func detokenize(_ text: String) -> String {
        var s = text
        // Number sequences such as dates and decimals lose their inner spaces.
        let ns = s as NSString
        var out = "", prev = 0
        for m in numSeq.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > prev {
                out += ns.substring(with: NSRange(location: prev, length: m.range.location - prev))
                out += ns.substring(with: m.range).replacingOccurrences(of: " ", with: "")
                prev = m.range.location + m.range.length
            }
        }
        out += ns.substring(from: prev)
        s = out
        func sub(_ r: NSRegularExpression, _ t: String) { s = r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t) }
        sub(bothAttach, "$1")
        sub(leftAttach, "$1")
        sub(rightAttach, "$1")
        // Quotes alternate between attaching to the right and to the left.
        for punc in ["'", "\"", "`"] {
            var count = 0
            var buf = ""
            for c in s {
                if String(c) == punc { buf += count % 2 == 0 ? "@RA" : "@LA"; count += 1 } else { buf.append(c) }
            }
            s = buf.replacingOccurrences(of: "@RA ", with: punc, options: .literal).replacingOccurrences(of: " @LA", with: punc, options: .literal)
                .replacingOccurrences(of: "@RA", with: punc, options: .literal).replacingOccurrences(of: "@LA", with: punc, options: .literal)
        }
        return s
    }
}

// MARK: - English input (sacremoses MosesPunctNormalizer and MosesTokenizer, English rules)

enum MosesEnglish {
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func sub(_ r: NSRegularExpression, _ s: String, _ t: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    // MARK: Normalise punctuation

    private static let normalizeRules: [(NSRegularExpression, String)] = {
        let nb = "\u{00A0}"
        let raw: [(String, String)] = [
            // extra whitespace
            ("\r", ""), ("\\(", " ("), ("\\)", ") "), (" +", " "), ("\\) ([.!:?;,])", ")$1"), ("\\( ", "("), (" \\)", ")"),
            ("(\\d) %", "$1%"), (" :", ":"), (" ;", ";"),
            // Penn quotes
            ("`", "'"), ("''", " \" "),
            // unicode punctuation
            ("„", "\""), ("“", "\""), ("”", "\""), ("–", "-"), ("—", " - "), (" +", " "), ("´", "'"),
            ("([a-zA-Z])‘([a-zA-Z])", "$1'$2"), ("([a-zA-Z])’([a-zA-Z])", "$1'$2"), ("‘", "'"), ("‚", "'"), ("’", "'"),
            ("''", "\""), ("´´", "\""), ("…", "..."),
            // French quotes
            (nb + "«" + nb, "\""), ("«" + nb, "\""), ("«", "\""), (nb + "»" + nb, "\""), (nb + "»", "\""), ("»", "\""),
            // pseudo spaces
            (nb + "%", "%"), ("nº" + nb, "nº "), (nb + ":", ":"), (nb + "ºC", " ºC"), (nb + "cm", " cm"), (nb + "\\?", "?"),
            (nb + "\\!", "!"), (nb + ";", ";"), ("," + nb, ", "), (" +", " "),
            // English quotation followed by comma, and numbers
            ("\"([,.]+)", "$1\""), ("(\\d)" + nb + "(\\d)", "$1.$2"),
        ]
        return raw.map { (regex($0.0), $0.1) }
    }()

    static func normalize(_ text: String) -> String {
        var s = text
        for (r, t) in normalizeRules { s = sub(r, s, t) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Tokenise

    private static let alnum = "\\p{L}\\p{M}\\p{N}"
    private static let alpha = "\\p{L}\\p{M}"
    private static let padNotAlnum = regex("([^\(alnum)\\s\\.'`,\\-])")
    private static let comma1 = regex("([^\\p{N}]),")
    private static let comma2 = regex(",([^\\p{N}])")
    private static let comma3 = regex("(\\p{N}),$")
    private static let en1 = regex("([^\(alpha)])'([^\(alpha)])")
    private static let en2 = regex("([^\(alpha)\\p{N}])'([\(alpha)])")
    private static let en3 = regex("([\(alpha)])'([^\(alpha)])")
    private static let en4 = regex("([\(alpha)])'([\(alpha)])")
    private static let en5 = regex("(\\p{N})'([s])")
    private static let dots = regex("\\.{2,}")
    private static let dotMarker = regex("(?:DOT)+MULTI")
    private static let trailingDotQuote = regex("\\.' ?$")

    private static let nonBreaking: Set<String> = Set("""
        A Adj Adm Adv Apr Asst Aug B Bart Bldg Brig Bros C Capt Cmdr Col Comdr Con Corp Cpl D DR Dec Dr Drs E Ens F Feb G Gen Gov H Hon \
        Hosp Hr I Insp J Jan Jul Jun K L Lt M MM MR MRS MS Maj Mar Messrs Mlle Mme Mr Mrs Ms Msgr N Nos Nov Nr O Oct Op Ord P Pfc Ph Prof \
        Pvt Q R Rep Reps Res Rev Rs Rt S Sen Sens Sep Sfc Sgt Sr St Supt Surg T U V W X Y Z e.g i.e rev v vs
        """.split(separator: " ").map(String.init))
    private static let numericOnly: Set<String> = ["No", "Art", "pp"]

    static func tokenize(_ input: String) -> [String] {
        var text = input.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value > 0x1F })).trimmingCharacters(in: .whitespaces)
        text = sub(padNotAlnum, text, " $1 ")
        // Dot runs stay together.
        do {
            let ns = text as NSString
            var out = "", prev = 0
            for m in dots.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: prev, length: m.range.location - prev))
                out += " " + String(repeating: "DOT", count: m.range.length) + "MULTI"
                if m.range.location + m.range.length < ns.length { out += " " }
                prev = m.range.location + m.range.length
            }
            out += ns.substring(from: prev)
            text = out
        }
        text = sub(comma1, text, "$1 , ")
        text = sub(comma2, text, " , $1")
        text = sub(comma3, text, "$1 , ")
        text = sub(en1, text, "$1 ' $2")
        text = sub(en2, text, "$1 ' $2")
        text = sub(en3, text, "$1 ' $2")
        text = sub(en4, text, "$1 '$2")
        text = sub(en5, text, "$1 '$2")
        text = splitFinalPeriods(text)
        text = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        text = sub(trailingDotQuote, text, " . ' ")
        // Put the dot runs back.
        do {
            let ns = text as NSString
            var out = "", prev = 0
            for m in dotMarker.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: prev, length: m.range.location - prev))
                out += String(repeating: ".", count: (m.range.length - 5) / 3)
                prev = m.range.location + m.range.length
            }
            out += ns.substring(from: prev)
            text = out
        }
        return text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// A word ending in a dot keeps it only when it is an abbreviation; otherwise the dot becomes its own token.
    private static func splitFinalPeriods(_ text: String) -> String {
        var tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let count = tokens.count
        for i in 0..<count {
            let token = tokens[i]
            guard token.count > 1, token.hasSuffix(".") else { continue }
            let prefix = String(token.dropLast())
            if prefix.contains("."), prefix.contains(where: { $0.isLetter }) { continue }
            if nonBreaking.contains(prefix), !numericOnly.contains(prefix) { continue }
            if i != count - 1, let first = tokens[i + 1].first, first.isLowercase { continue }
            if numericOnly.contains(prefix), i + 1 < count, let first = tokens[i + 1].first, first.isASCII, first.isNumber { continue }
            tokens[i] = prefix + " ."
        }
        return tokens.joined(separator: " ")
    }
}
