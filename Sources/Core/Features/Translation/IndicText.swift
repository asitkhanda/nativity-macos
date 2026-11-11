import Foundation

/// Text preparation for IndicTrans2, ported from AI4Bharat's IndicTransToolkit (IndicProcessor) and the indic-nlp-library
/// pieces it uses (MIT licensed). The model was trained on text prepared this way, so the steps must match: punctuation
/// clean-up, numeral and entity placeholders, per-script normalisation, punctuation splitting, and conversion of every
/// Brahmic script into Devanagari so one vocabulary serves all of them.
enum IndicText {

    // MARK: Language codes

    /// FLORES code (as IndicTrans2 names languages) for each of the app's language ids, or nil when the model has none.
    static let flores: [String: String] = [
        "as": "asm_Beng", "bn": "ben_Beng", "brx": "brx_Deva", "doi": "doi_Deva", "gu": "guj_Gujr", "hi": "hin_Deva",
        "kn": "kan_Knda", "ks": "kas_Arab", "kok": "gom_Deva", "mai": "mai_Deva", "ml": "mal_Mlym", "mni": "mni_Mtei",
        "mr": "mar_Deva", "ne": "npi_Deva", "or": "ory_Orya", "pa": "pan_Guru", "sa": "san_Deva", "sat": "sat_Olck",
        "sd": "snd_Deva", "ta": "tam_Taml", "te": "tel_Telu", "ur": "urd_Arab",
    ]

    /// The ISO code the toolkit uses to pick a normaliser and script (several FLORES codes share one).
    static func isoCode(_ flores: String) -> String {
        let map: [String: String] = [
            "asm_Beng": "as", "awa_Deva": "hi", "ben_Beng": "bn", "bho_Deva": "hi", "brx_Deva": "hi", "doi_Deva": "hi",
            "eng_Latn": "en", "gom_Deva": "kK", "gon_Deva": "hi", "guj_Gujr": "gu", "hin_Deva": "hi", "hne_Deva": "hi",
            "kan_Knda": "kn", "kas_Arab": "ur", "kas_Deva": "hi", "kha_Latn": "en", "lus_Latn": "en", "mag_Deva": "hi",
            "mai_Deva": "hi", "mal_Mlym": "ml", "mar_Deva": "mr", "mni_Beng": "bn", "mni_Mtei": "hi", "npi_Deva": "ne",
            "ory_Orya": "or", "pan_Guru": "pa", "san_Deva": "hi", "sat_Olck": "or", "snd_Arab": "ur", "snd_Deva": "hi",
            "tam_Taml": "ta", "tel_Telu": "te", "urd_Arab": "ur", "unr_Deva": "hi",
        ]
        return map[flores] ?? "hi"
    }

    // MARK: Entry point

    /// Prepares one sentence for the model: the language tags and the processed text, plus the placeholders to put back afterwards.
    static func preprocess(_ sentence: String, flores: String) -> (text: String, placeholders: [(String, String)]) {
        let iso = isoCode(flores)
        var s = punctuationNormalised(sentence)
        var mapped = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if let d = digitMap[u.value], let r = Unicode.Scalar(d) { mapped.append(r) } else { mapped.append(u) }
        }
        s = String(mapped)
        let wrapped = wrapPlaceholders(s)
        s = wrapped.text
        let script = String(flores.split(separator: "_").last ?? "")
        let transliterate = !["Arab", "Aran", "Olck", "Mtei", "Latn"].contains(script)

        let normalised = IndicNormalizer.normalize(s.trimmingCharacters(in: .whitespacesAndNewlines), iso: iso)
        var joined = trivialTokenize(normalised, iso: iso).joined(separator: " ")
        if transliterate {
            joined = UnicodeTransliterator.transliterate(joined, from: iso, to: "hi").replacingOccurrences(of: " ् ", with: "्", options: .literal)
        }
        return ("\(flores) eng_Latn \(joined.trimmingCharacters(in: .whitespacesAndNewlines))", wrapped.map)
    }

    /// Turns the model's English into the final sentence: restores placeholders, then joins the tokens as English prose.
    static func postprocessEnglish(_ raw: String, placeholders: [(String, String)]) -> String {
        var s = raw
        for (k, v) in placeholders { s = s.replacingOccurrences(of: k, with: v, options: .literal) }
        return EnglishDetokenizer.detokenize(s.split(separator: " ", omittingEmptySubsequences: false).map(String.init))
    }

    // MARK: Punctuation and digits

    private static func regex(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }

    private static func sub(_ r: NSRegularExpression, _ s: String, _ template: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    private static let punctRules: [(NSRegularExpression, String)] = [
        (regex("\r"), ""), (regex("\\(\\s*"), "("), (regex("\\s*\\)"), ")"), (regex("\\s:\\s?"), ":"), (regex("\\s;\\s?"), ";"),
        (regex("[`´‘‚’]"), "'"), (regex("[„“”«»]"), "\""), (regex("[–—]"), "-"), (regex(",\u{00A0}"), ", "),
        (regex("\u{00A0}%"), "%"),
    ]
    private static let multiSpace = regex("[ ]{2,}")
    private static let endBracket = regex("\\) ([\\.!:?;,])")
    private static let digitPercent = regex("(\\d) %")
    private static let doubleQuotePunc = regex("\"([,\\.]+)")
    private static let digitSpaceDigit = regex("(\\d)\u{00A0}(\\d)")
    private static let spaceBeforeMarks = regex("\u{00A0}([?!;])")

    static func punctuationNormalised(_ text: String) -> String {
        var s = text
        for (r, t) in punctRules { s = sub(r, s, t) }
        s = sub(spaceBeforeMarks, s, "$1")          // the toolkit strips a non-breaking space before ? ! ;
        s = sub(multiSpace, s, " ")
        s = sub(endBracket, s, ")$1")
        s = sub(digitPercent, s, "$1%")
        s = sub(doubleQuotePunc, s, "$1\"")
        s = sub(digitSpaceDigit, s, "$1.$2")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Digits of every Indic script (and Arabic-Indic) to ASCII.
    static let digitMap: [UInt32: UInt32] = {
        var m: [UInt32: UInt32] = [:]
        // Zero of each script, then +1...+9 (Telugu zero is not in the toolkit's table but its 1-9 are).
        let zeros: [UInt32] = [0x09e6, 0x0ae6, 0x0ce6, 0x0966, 0x0660, 0xabf0, 0x0b66, 0x0a66, 0x1c50, 0x06f0]
        for z in zeros { for d in 0...9 { m[z + UInt32(d)] = 0x30 + UInt32(d) } }
        for d in 1...9 { m[0x0c66 + UInt32(d)] = 0x30 + UInt32(d) }
        return m
    }()

    // MARK: Placeholders for numbers, links, e-mail addresses and tags

    private static let emailRe = regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Z|a-z]{2,}")
    private static let urlRe = regex("\\b(?<![\\w/.])(?:(?:https?|ftp)://)?(?:(?:[\\w-]+\\.)+(?!\\.))(?:[\\w/\\-?#&=%.]+)+(?!\\.\\w+)\\b")
    private static let numeralRe = regex("(~?\\d+\\.?\\d*\\s?%?\\s?-?\\s?~?\\d+\\.?\\d*\\s?%|~?\\d+%|\\d+[-\\/.,:']\\d+[-\\/.,:'+]\\d+(?:\\.\\d+)?|\\d+[-\\/.:'+]\\d+(?:\\.\\d+)?)")
    private static let otherRe = regex("[A-Za-z0-9]*[#|@]\\w+")

    /// Copied from the toolkit, including its missing comma that joins two entries into one.
    private static let failureCases = ["آی ڈی ", "ꯑꯥꯏꯗꯤ", "आईडी", "आई . डी . ", "आई . डी .", "आई. डी. ", "आई. डी.", "आय. डी. ", "आय. डी.",
        "आय . डी . ", "आय . डी .आइ . डी . ", "आइ . डी .", "आइ. डी. ", "आइ. डी.", "ऐटि", "آئی ڈی ", "ᱟᱭᱰᱤ ᱾", "आयडी", "ऐडि", "आइडि", "ᱟᱭᱰᱤ"]

    static func wrapPlaceholders(_ input: String) -> (text: String, map: [(String, String)]) {
        var text = input
        var serial = 1
        var map: [(String, String)] = []
        for (idx, re) in [emailRe, urlRe, numeralRe, otherRe].enumerated() {
            // The toolkit walks a set, so its numbering order is arbitrary; first-appearance order is used here.
            var seen: [String] = []
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range, in: text) else { continue }
                let match = String(text[r])
                if !seen.contains(match) { seen.append(match) }
            }
            for match in seen {
                if idx == 1, match.replacingOccurrences(of: ".", with: "", options: .literal).count < 4 { continue }
                if idx == 2, match.replacingOccurrences(of: " ", with: "", options: .literal).replacingOccurrences(of: ".", with: "", options: .literal).replacingOccurrences(of: ":", with: "", options: .literal).count < 4 { continue }
                let n = serial
                for f in ["<ID\(n)>", "< ID\(n) >", "[ID\(n)]", "[ ID\(n) ]", "[ID \(n)]", "<ID\(n)]", "< ID\(n)]", "<ID\(n) ]",
                          "<id\(n)>", "< id\(n) >", "[id\(n)]", "[ id\(n) ]", "[id \(n)]", "<id\(n)]", "< id\(n)]", "<id\(n) ]"] {
                    map.append((f, match))
                }
                // Spellings of "ID" the model has been seen to write in other scripts.
                for c in failureCases {
                    for f in ["<\(c)\(n)>", "< \(c)\(n) >", "< \(c) \(n) >", "<\(c) \(n)]", "< \(c) \(n) ]", "[\(c)\(n)]", "[\(c) \(n)]",
                              "[ \(c)\(n) ]", "[ \(c) \(n) ]", "\(c) \(n)", "\(c)\(n)"] { map.append((f, match)) }
                }
                text = text.replacingOccurrences(of: match, with: "<ID\(n)>", options: .literal)
                serial += 1
            }
        }
        text = sub(regex("\\s+"), text, " ").replacingOccurrences(of: ">/", with: ">", options: .literal).replacingOccurrences(of: "]/", with: "]", options: .literal)
        return (text, map)
    }

    // MARK: Splitting on punctuation (indic-nlp trivial_tokenize)

    private static func isPunct(_ u: UInt32, urdu: Bool) -> Bool {
        if u < 128 { return (0x21...0x2f).contains(u) || (0x3a...0x40).contains(u) || (0x5b...0x60).contains(u) && u != 0x5c || (0x7b...0x7e).contains(u) }
        if urdu { return [0x0609, 0x060A, 0x060C, 0x061E, 0x066A, 0x066B, 0x066C, 0x066D, 0x06D4].contains(u) }
        return [0x0964, 0x0965, 0xAAF1, 0xAAF0, 0xABEB, 0xABEC, 0xABED, 0xABEE, 0xABEF, 0x1C7E, 0x1C7F].contains(u)
    }
    private static let numSeq = regex("([0-9]+ [,.:/] )+[0-9]+")

    static func trivialTokenize(_ text: String, iso: String) -> [String] {
        let urdu = iso == "ur"
        var out = ""
        for u in text.replacingOccurrences(of: "\t", with: " ", options: .literal).unicodeScalars {
            if isPunct(u.value, urdu: urdu) { out += " \(Character(u)) " } else { out.unicodeScalars.append(u) }
        }
        var s = sub(regex("[ ]+"), out, " ").trimmingCharacters(in: CharacterSet(charactersIn: " "))
        if urdu { return s.components(separatedBy: " ") }
        // Numbers and dates written with separators stay in one piece.
        var rebuilt = "", prev = s.startIndex
        for m in numSeq.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s), r.lowerBound > prev else { continue }
            rebuilt += s[prev..<r.lowerBound] + s[r].replacingOccurrences(of: " ", with: "", options: .literal)
            prev = r.upperBound
        }
        rebuilt += s[prev...]
        s = rebuilt
        return s.components(separatedBy: " ")
    }
}

// MARK: - Script normalisation (indic-nlp IndicNormalizerFactory, default settings)

/// Ordered text replacements per script, as in the toolkit's normalisers. Two quirks of the toolkit are kept on purpose because
/// the model was trained on its output: the "decomposed nukta" letters come out with the literal text `़`, and the
/// colon-to-visarga rule never fires (its pattern is mistyped in the toolkit).
enum IndicNormalizer {
    private static let invisible: [(String, String)] = [
        ("\u{FEFF}", ""), ("\u{FFFE}", ""), ("\u{2060}", ""), ("\u{00AD}", ""), ("\u{200B}", " "), ("\u{00A0}", " "),
        ("\u{200C}", ""), ("\u{200D}", ""),
        // punctuation clean-up (NormalizerI._normalize_punctuations)
        ("„", "\""), ("“", "\""), ("”", "\""), ("–", "-"), ("—", " - "), ("´", "'"), ("‘", "'"), ("‚", "'"), ("’", "'"),
        ("''", "\""), ("´´", "\""), ("…", "..."),
    ]

    private static func nukta(_ base: String, _ n: String) -> String { base + n }

    /// Replacements applied after the common clean-up, by the toolkit's ISO code.
    private static let after: [String: [(String, String)]] = {
        let dn = "\u{093C}"
        let devanagari: [(String, String)] = [
            ("\u{0972}", "\u{090F}"), ("\u{0929}", "\u{0928}" + dn), ("\u{0931}", "\u{0930}" + dn), ("\u{0934}", "\u{0933}" + dn),
            ("\u{0958}", "\u{0915}" + dn), ("\u{0959}", "\u{0916}" + dn), ("\u{095A}", "\u{0917}" + dn), ("\u{095B}", "\u{091C}" + dn),
            ("\u{095C}", "\u{0921}" + dn), ("\u{095D}", "\u{0922}" + dn), ("\u{095E}", "\u{092B}" + dn), ("\u{095F}", "\u{092F}" + dn),
            ("|", "\u{0964}"),
        ]
        let bn = "\u{09BC}"
        let bengali: [(String, String)] = [
            ("\u{09DC}", "\u{09A1}" + bn), ("\u{09DD}", "\u{09A2}" + bn), ("\u{09DF}", "\u{09AF}" + bn),
            ("\u{09E4}", "\u{0964}"), ("\u{09E5}", "\u{0965}"), ("|", "\u{0964}"), ("\u{09F7}", "\u{0964}"),
            ("\u{09C7}\u{09BE}", "\u{09CB}"), ("\u{09C7}\u{09D7}", "\u{09CC}"),
        ]
        let gm = "\u{0A3C}"
        let gurmukhi: [(String, String)] = [
            ("\u{0A33}", "\u{0A32}" + gm), ("\u{0A36}", "\u{0A38}" + gm), ("\u{0A59}", "\u{0A16}" + gm), ("\u{0A5A}", "\u{0A17}" + gm),
            ("\u{0A5B}", "\u{0A1C}" + gm), ("\u{0A5E}", "\u{0A2B}" + gm), ("\u{0A64}", "\u{0964}"), ("\u{0A65}", "\u{0965}"), ("|", "\u{0964}"),
        ]
        let or = "\u{0B3C}"
        let oriya: [(String, String)] = [
            ("\u{0B05}\u{0B3E}", "\u{0B06}"), ("\u{0B0F}\u{0B57}", "\u{0B10}"), ("\u{0B13}\u{0B57}", "\u{0B14}"),
            ("\u{0B5C}", "\u{0B21}" + or), ("\u{0B5D}", "\u{0B22}" + or), ("\u{0B64}", "\u{0964}"), ("\u{0B65}", "\u{0965}"),
            ("\u{0B7C}", "\u{0964}"), ("\u{0B35}", "\u{0B2C}"), ("\u{0B47}\u{0B56}", "\u{0B58}"), ("\u{0B47}\u{0B3E}", "\u{0B4B}"),
            ("\u{0B47}\u{0B57}", "\u{0B4C}"),
        ]
        return [
            "hi": devanagari, "mr": devanagari, "sa": devanagari, "kK": devanagari, "ne": devanagari, "sd": devanagari,
            "bn": bengali, "as": bengali, "pa": gurmukhi, "or": oriya,
            "gu": [("\u{0AE4}", "\u{0964}"), ("\u{0AE5}", "\u{0965}")],
            "ta": [("\u{0BE4}", "\u{0964}"), ("\u{0BE5}", "\u{0965}"), ("\u{0B92}\u{0BD7}", "\u{0B94}"), ("\u{0BC6}\u{0BBE}", "\u{0BCA}"),
                   ("\u{0BC7}\u{0BBE}", "\u{0BCB}"), ("\u{0BC6}\u{0BD7}", "\u{0BCC}")],
            "te": [("\u{0C64}", "\u{0964}"), ("\u{0C65}", "\u{0965}"), ("\u{0C46}\u{0C56}", "\u{0C48}")],
            "kn": [("\u{0CE4}", "\u{0964}"), ("\u{0CE5}", "\u{0965}"), ("\u{0CBF}\u{0CD5}", "\u{0CC0}"), ("\u{0CC6}\u{0CD5}", "\u{0CC7}"),
                   ("\u{0CC6}\u{0CD6}", "\u{0CC8}"), ("\u{0CC6}\u{0CC2}", "\u{0CCA}"), ("\u{0CCA}\u{0CD5}", "\u{0CCB}")],
            "ml": [("\u{0D64}", "\u{0964}"), ("\u{0D65}", "\u{0965}"), ("\u{0D46}\u{0D3E}", "\u{0D4A}"), ("\u{0D47}\u{0D3E}", "\u{0D4B}"),
                   ("\u{0D46}\u{0D57}", "\u{0D4C}"), ("\u{0D57}", "\u{0D4C}")],
        ]
    }()

    private static let gurmukhiVowelsFirst: [(String, String)] = [
        ("\u{0A05}\u{0A3E}", "\u{0A06}"), ("\u{0A72}\u{0A3F}", "\u{0A07}"), ("\u{0A72}\u{0A40}", "\u{0A08}"), ("\u{0A73}\u{0A41}", "\u{0A09}"),
        ("\u{0A73}\u{0A42}", "\u{0A0A}"), ("\u{0A72}\u{0A47}", "\u{0A0F}"), ("\u{0A05}\u{0A48}", "\u{0A10}"), ("\u{0A73}\u{0A4B}", "\u{0A13}"),
        ("\u{0A05}\u{0A4C}", "\u{0A14}"),
    ]
    private static let malayalamChilluFirst: [(String, String)] = [
        ("\u{0D23}\u{0D4D}\u{200D}", "\u{0D7A}"), ("\u{0D28}\u{0D4D}\u{200D}", "\u{0D7B}"), ("\u{0D30}\u{0D4D}\u{200D}", "\u{0D7C}"),
        ("\u{0D32}\u{0D4D}\u{200D}", "\u{0D7D}"), ("\u{0D33}\u{0D4D}\u{200D}", "\u{0D7E}"), ("\u{0D15}\u{0D4D}\u{200D}", "\u{0D7F}"),
    ]

    static func normalize(_ input: String, iso: String) -> String {
        if iso == "ur" { return UrduNormalizer.normalize(input) }
        var s = input
        if iso == "ml" { for (a, b) in malayalamChilluFirst { s = s.replacingOccurrences(of: a, with: b, options: .literal) } }
        if iso == "pa" { for (a, b) in gurmukhiVowelsFirst { s = s.replacingOccurrences(of: a, with: b, options: .literal) } }
        guard let rules = after[iso] else {
            // Languages without a dedicated normaliser still get the common clean-up.
            for (a, b) in invisible { s = s.replacingOccurrences(of: a, with: b, options: .literal) }
            return s
        }
        for (a, b) in invisible { s = s.replacingOccurrences(of: a, with: b, options: .literal) }
        for (a, b) in rules { s = s.replacingOccurrences(of: a, with: b, options: .literal) }
        if let (lo, hi, visarga) = visarga[iso] { s = colonToVisarga(s, lo, hi, visarga) }
        return s
    }

    /// Colon after a letter of the script (block lo...hi) becomes that script's visarga, as the toolkit's last step.
    private static func colonToVisarga(_ s: String, _ lo: UInt32, _ hi: UInt32, _ visarga: UInt32) -> String {
        var out = String.UnicodeScalarView()
        let u = Array(s.unicodeScalars)
        var i = 0
        while i < u.count {
            if i + 1 < u.count, u[i + 1] == ":", (lo...hi).contains(u[i].value) {
                out.append(u[i]); out.append(Unicode.Scalar(visarga)!); i += 2
            } else { out.append(u[i]); i += 1 }
        }
        return String(out)
    }

    private static let visarga: [String: (UInt32, UInt32, UInt32)] = {
        var m: [String: (UInt32, UInt32, UInt32)] = [
            "bn": (0x0980, 0x09ff, 0x0983), "as": (0x0980, 0x09ff, 0x0983), "pa": (0x0a00, 0x0a7f, 0x0a03), "gu": (0x0a80, 0x0aff, 0x0a83),
            "or": (0x0b00, 0x0b7f, 0x0b03), "ta": (0x0b80, 0x0bff, 0x0b83), "te": (0x0c00, 0x0c7f, 0x0c03), "kn": (0x0c80, 0x0cff, 0x0c83),
            "ml": (0x0d00, 0x0d7f, 0x0d03),
        ]
        for l in ["hi", "mr", "sa", "kK", "ne", "sd"] { m[l] = (0x0900, 0x097f, 0x0903) }
        return m
    }()
}

// MARK: - Urdu

/// The toolkit's Urdu normaliser is a trimmed copy of UrduHack. Not ported yet: text passes through unchanged apart from the
/// common clean-up, which the harness reports as a known difference.
enum UrduNormalizer {
    static func normalize(_ s: String) -> String { s }
}

// MARK: - Script conversion by code-point offset (indic-nlp UnicodeIndicTransliterator)

enum UnicodeTransliterator {
    static let start: [String: UInt32] = [
        "hi": 0x0900, "mr": 0x0900, "ne": 0x0900, "sa": 0x0900, "kK": 0x0900, "sd": 0x0900, "bn": 0x0980, "as": 0x0980,
        "pa": 0x0A00, "gu": 0x0A80, "or": 0x0B00, "ta": 0x0B80, "te": 0x0C00, "kn": 0x0C80, "ml": 0x0D00,
    ]

    /// Tamil has no voiced or aspirated plosives, so those letters map to the plain ones (indic-nlp's exceptions).
    private static func tamilOffset(_ offsetIn: Int) -> Int {
        var o = offsetIn
        if o >= 0x15, o <= 0x28, o != 0x1C, !((o - 0x15) % 5 == 0 || (o - 0x15) % 5 == 4) { o = 0x15 + 5 * ((o - 0x15) / 5) }
        if [0x2B, 0x2C, 0x2D].contains(o) { o = 0x2A }
        if o == 0x36 { o = 0x37 }
        return o
    }

    /// Moves every letter in the shared range 0x00-0x6F of one Brahmic block to the same slot of another, as the toolkit does.
    static func transliterate(_ text: String, from: String, to: String) -> String {
        guard let a = start[from], let b = start[to] else { return text }
        var out = String.UnicodeScalarView()
        for u in text.unicodeScalars {
            let off = Int64(u.value) - Int64(a)
            if off >= 0, off <= 0x6F, u.value != 0x0964, u.value != 0x0965 {
                let o = to == "ta" ? tamilOffset(Int(off)) : Int(off)
                if let n = Unicode.Scalar(b + UInt32(o)) { out.append(n) } else { out.append(u) }
            } else { out.append(u) }
        }
        return String(out)
    }
}

// MARK: - English output (sacremoses MosesDetokenizer, English rules)

enum EnglishDetokenizer {
    private static func isOnly(_ t: String, _ set: (Character) -> Bool) -> Bool { !t.isEmpty && t.allSatisfy(set) }

    static func detokenize(_ tokensIn: [String]) -> String {
        var text = " " + tokensIn.joined(separator: " ") + " "
        text = text.replacingOccurrences(of: " @-@ ", with: "-", options: .literal)
        for (a, b) in [("&bar;", "|"), ("&#124;", "|"), ("&lt;", "<"), ("&gt;", ">"), ("&bra;", "["), ("&ket;", "]"), ("&quot;", "\""),
                       ("&apos;", "'"), ("&#91;", "["), ("&#93;", "]"), ("&amp;", "&")] { text = text.replacingOccurrences(of: a, with: b, options: .literal) }
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        var out = "", prepend = " "
        var quotes: [String: Int] = [:]
        let punct: Set<Character> = [",", ".", "?", "!", ":", ";", "\\", "%", "}", "]", ")"]
        for (i, token) in tokens.enumerated() {
            let currency: (Character) -> Bool = { $0.unicodeScalars.first?.properties.generalCategory == .currencySymbol || "([{¿¡".contains($0) }
            if isOnly(token, currency) {
                out += prepend + token; prepend = ""
            } else if isOnly(token, { punct.contains($0) }) {
                out += token; prepend = " "
            } else if i > 0, token.hasPrefix("'"), token.count > 1, token.dropFirst().first!.isLetter {
                out += token; prepend = " "
            } else if ["'", "\"", "`", "``", "''"].contains(token) {
                let n = quotes[token, default: 0]
                if n % 2 == 0 {
                    if token == "'", i > 0, tokens[i - 1].hasSuffix("s") { out += token; prepend = " " }
                    else { out += prepend + token; prepend = ""; quotes[token] = n + 1 }
                } else { out += token; prepend = " "; quotes[token] = n + 1 }
            } else {
                out += prepend + token; prepend = " "
            }
        }
        while out.contains("  ") { out = out.replacingOccurrences(of: "  ", with: " ", options: .literal) }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
