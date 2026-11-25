import Foundation

/// How one language's letters are written in English letters. The values are generated (`IndicRomanConfig.all`) from the Python engine in
/// `project/benchmarks/roman-translit` (indic.py), where they were tuned against real romanisations; keep the two giving the same words.
struct IndicRomanConfig {
    enum Schwa { case hindi, bengali, none }
    enum NasalRule { case hindi, dravidian, fixed }
    enum BengaliFinal { case high, always, none }
    var language: String
    var base: Int
    var schwa: Schwa
    var medial: Bool
    var inherent: String
    var nasalFinal: String
    var nasalRule: NasalRule
    var chandSilent: Bool
    var yaphala: Bool
    var mlPairs: Bool
    var tamilVoicing: Bool
    var viramaFinal: String
    var thVoiced: String
    var retro: [String]
    var bnFinal: BengaliFinal
    var conjFinalKeep: Bool
    var nukta: [Int: String]
    var ddh: [String]
    var cons: [Int: String]
    var vow: [Int: String]
    var sign: [Int: String]
}

/// Words borrowed from English, per language (see `IndicRomanLexicon_xx.swift`).
enum IndicRomanLexicon {}

/// Writes a language in English letters the way people type it ("main kal office jaunga"): the language's own words become everyday Roman
/// spelling, and anything else (English words already written in Latin, numbers, punctuation) is left alone. Rules, plus a list of English
/// words the language borrows ("स्कूल" is "school", not "skul"). Measured against real romanisations (Dakshina, held-out sentences): Hindi
/// matches an annotator's spelling for 73% of words and some annotator's for 93%, where Apple's built-in conversion gave 38% and 75%;
/// see `project/benchmarks/roman-translit/results.md` for every language.
enum IndicRoman {
    /// Languages with rules, by language id.
    static func supports(_ language: String) -> Bool { IndicRomanConfig.all[language] != nil }

    /// Converts a piece of text in the given language. Danda becomes a full stop and the language's digits become ordinary digits.
    static func convert(_ text: String, language: String) -> String {
        guard let config = IndicRomanConfig.all[language] else { return text }
        let lexicon = lexicon(language)
        var out = ""
        var run = String.UnicodeScalarView()
        func flush() {
            guard !run.isEmpty else { return }
            let w = String(run)
            out += lexicon[lexiconKey(w, language)] ?? split(w, language: language, lexicon: lexicon, config: config) ?? rules(w, config: config)
            run = String.UnicodeScalarView()
        }
        let scalars = Array(text.unicodeScalars)
        for (k, scalar) in scalars.enumerated() {
            let v = Int(scalar.value)
            let offset = v - config.base
            if (0...0x7F).contains(offset) {
                if offset == 0x64 || offset == 0x65 { flush(); out += "." }                                     // danda
                else if (0x66...0x6F).contains(offset) { flush(); out.unicodeScalars.append(Unicode.Scalar(UInt32(0x30 + offset - 0x66))!) }
                else { run.append(scalar) }
            } else if v == 0x0964 || v == 0x0965 { flush(); out += "." }
            else if (v == 0x200C || v == 0x200D) && !run.isEmpty { run.append(scalar) }                         // joiners inside a word
            else if (v == 0x27 || v == 0x2019) && !run.isEmpty && k + 1 < scalars.count && (0...0x7F).contains(Int(scalars[k + 1].value) - config.base) { run.append(scalar) }   // ka'na
            else { flush(); out.unicodeScalars.append(scalar) }
        }
        flush()
        return out
    }

    /// One word.
    static func word(_ w: String, language: String) -> String {
        guard let config = IndicRomanConfig.all[language] else { return w }
        let lex = lexicon(language)
        return lex[lexiconKey(w, language)] ?? split(w, language: language, lexicon: lex, config: config) ?? rules(w, config: config)
    }

    // MARK: Word lists

    /// Odia writers separate "all of them" from the word before it ("scenario gudika", "gumfa sabu"), so a word that ends in one of these is
    /// written as the word and the ending.
    private static let oriyaEndings = ["ଗୁଡ଼ିକ", "ଗୁଡିକ", "ସବୁ"]
    private static func split(_ w: String, language: String, lexicon: [String: String], config: IndicRomanConfig) -> String? {
        guard language == "or" else { return nil }
        for ending in oriyaEndings where w.hasSuffix(ending) && w.unicodeScalars.count >= ending.unicodeScalars.count + 3 {
            let stem = String(w.dropLast(ending.count))
            return (lexicon[lexiconKey(stem, language)] ?? rules(stem, config: config)) + " " + rules(ending, config: config)
        }
        return nil
    }

    /// The key a word is looked up under. Odia spelling varies in letters that sound alike (ଣ ନ, ଶ ସ ଷ, short and long vowels, a final halant), so its word
    /// list is keyed without those differences; the same function made the keys (odia_loan_lexicon.py).
    private static func lexiconKey(_ w: String, _ language: String) -> String {
        guard language == "or" else { return otherKey(w, language) }
        let map: [UInt32: UInt32] = [0x0B23: 0x0B28, 0x0B36: 0x0B38, 0x0B37: 0x0B38, 0x0B40: 0x0B3F, 0x0B42: 0x0B41, 0x0B08: 0x0B07, 0x0B0A: 0x0B09, 0x0B02: 0x0B28,
                                      0x0B01: 0x0B28, 0x0B71: 0x0B35, 0x0B5C: 0x0B21, 0x0B5D: 0x0B22]
        var scalars: [UInt32] = []
        for c in w.unicodeScalars.map(\.value) where ![0x0B3C, 0x200C, 0x200D, 0x27, 0x2019].contains(c) { scalars.append(map[c] ?? c) }
        while scalars.last == 0x0B4D { scalars.removeLast() }
        var out = String.UnicodeScalarView()
        for c in scalars { out.append(Unicode.Scalar(c)!) }
        return String(out)
    }

    /// The same idea for the other scripts, by letter position (they share one layout): long and short vowels, the nasal marks, ण and न, the three s
    /// letters, the dotted letters and a final virama are not told apart. Must match `canon` in fwd_all.py.
    private static func otherKey(_ w: String, _ language: String) -> String {
        guard let base = IndicRomanConfig.all[language]?.base else { return w }
        let map: [Int: Int] = [0x08: 0x07, 0x0A: 0x09, 0x40: 0x3F, 0x42: 0x41, 0x01: 0x02, 0x23: 0x28, 0x36: 0x38, 0x37: 0x38, 0x58: 0x15, 0x59: 0x16,
                               0x5A: 0x17, 0x5B: 0x1C, 0x5C: 0x21, 0x5D: 0x22, 0x5E: 0x2B, 0x5F: 0x2F]
        let chillu: [UInt32: [UInt32]] = [0x0D7A: [0x0D23, 0x0D4D], 0x0D7B: [0x0D28, 0x0D4D], 0x0D7C: [0x0D30, 0x0D4D], 0x0D7D: [0x0D32, 0x0D4D],
                                          0x0D7E: [0x0D33, 0x0D4D], 0x0D7F: [0x0D15, 0x0D4D]]
        var expanded: [UInt32] = []
        for c in w.unicodeScalars.map(\.value) { if language == "ml", let parts = chillu[c] { expanded += parts } else { expanded.append(c) } }
        var scalars: [UInt32] = []
        for c in expanded {
            if c == UInt32(base + 0x3C) || c == 0x200C || c == 0x200D || c == 0x27 || c == 0x2019 { continue }
            let offset = Int(c) - base
            scalars.append((0...0x7F).contains(offset) ? UInt32(base + (map[offset] ?? offset)) : c)
        }
        while scalars.last == UInt32(base + 0x4D) { scalars.removeLast() }
        var out = String.UnicodeScalarView()
        for c in scalars { out.append(Unicode.Scalar(c)!) }
        return String(out)
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: [String: [String: String]] = [:]

    private static func lexicon(_ language: String) -> [String: String] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let hit = cache[language] { return hit }
        let text: String
        switch language {
        case "hi": text = IndicRomanLexicon.hi
        case "mr": text = IndicRomanLexicon.mr
        case "gu": text = IndicRomanLexicon.gu
        case "pa": text = IndicRomanLexicon.pa
        case "bn": text = IndicRomanLexicon.bn
        case "or": text = IndicRomanLexicon.or
        case "ta": text = IndicRomanLexicon.ta
        case "te": text = IndicRomanLexicon.te
        case "kn": text = IndicRomanLexicon.kn
        case "ml": text = IndicRomanLexicon.ml
        default: text = ""
        }
        var map = [String: String](minimumCapacity: 2000)
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            if parts.count == 2 { map[String(parts[0])] = String(parts[1]) }
        }
        cache[language] = map
        return map
    }

    // MARK: Rules (a line-for-line port of indic.py)

    private struct Unit {
        enum Kind { case consonant, vowel, digit, nasal, addak }
        var kind: Kind
        var roman = ""
        var off = -1               // the letter's offset in its script block, for consonants that have one
        var hasOff = false
        var dotted = false         // a consonant written with the dot below
        var schwa = 0              // for vowels: 0 not an inherent vowel, 1 inherent, 2 inherent after ya-phala
    }

    private static let virama = 0x4D, nukta = 0x3C, chand = 0x01, anus = 0x02, visarga = 0x03
    private static let nukta_forms: [Int: String] = [0x15: "q", 0x16: "kh", 0x17: "g", 0x1C: "z", 0x21: "d", 0x22: "dh", 0x2B: "f", 0x2F: "y", 0x38: "sh"]
    private static let voiceBase: [Int: String] = [0x15: "g", 0x1A: "s", 0x1F: "d", 0x2A: "b"]
    private static let nasals: Set<Int> = [0x19, 0x1E, 0x23, 0x28, 0x29, 0x2E]
    private static let doubled: [String: String] = ["dh": "ddh", "bh": "bbh", "th": "tth", "kh": "kkh", "gh": "ggh", "ch": "cch", "jh": "jjh", "ph": "pph"]
    private static let chillu: [Int: String] = [0x7A: "n", 0x7B: "n", 0x7C: "r", 0x7D: "l", 0x7E: "l", 0x7F: "k"]

    static func rules(_ word: String, config o: IndicRomanConfig) -> String {
        let lang = o.language
        let cps = word.unicodeScalars.map { Int($0.value) }
        let n = cps.count
        func off(_ k: Int) -> Int { let d = cps[k] - o.base; return (0..<0x80).contains(d) ? d : -1 }
        var units: [Unit] = []
        var i = 0
        while i < n {
            let d = off(i)
            if o.cons[d] != nil {
                var r: String
                var dotted = false
                if ["hi", "mr", "gu", "pa", "bn", "or"].contains(lang), d == 0x15, i + 2 < n, off(i + 1) == virama, off(i + 2) == 0x37 {
                    r = lang == "bn" ? "kkh" : "ksh"; i += 3
                } else if ["hi", "mr", "gu", "or"].contains(lang), d == 0x1C, i + 2 < n, off(i + 1) == virama, off(i + 2) == 0x1E {
                    r = ["hi", "gu", "or"].contains(lang) ? "gy" : "dny"; i += 3
                } else if lang == "bn", d == 0x1C, i + 2 < n, off(i + 1) == virama, off(i + 2) == 0x1E {
                    r = "gg"; i += 3
                } else {
                    if i + 1 < n, off(i + 1) == nukta, let form = nukta_forms[d] {
                        let own = o.nukta[d]
                        r = (own != nil && !own!.isEmpty) ? own! : form; i += 2; dotted = true
                    } else { r = o.cons[d]!; i += 1 }
                    if (r == "d" || r == "dh"), d == 0x21 || d == 0x22, i >= 2, off(i - 1) == nukta, o.nukta.isEmpty { r = d == 0x21 ? o.ddh[0] : o.ddh[1] }
                }
                units.append(Unit(kind: .consonant, roman: r, off: d, hasOff: true, dotted: dotted))
                var nxt = i < n ? off(i) : -1
                if o.yaphala, nxt == virama, i + 1 < n, off(i + 1) == 0x2F, units.count == 1, !["r", "sh", "y"].contains(r) {
                    i += 2
                    units.append(Unit(kind: .consonant, roman: "y", off: 0x2F, hasOff: true))
                    nxt = i < n ? off(i) : -1
                    if let s = o.sign[nxt] { i += 1; units.append(Unit(kind: .vowel, roman: s)) } else { units.append(Unit(kind: .vowel, roman: "a")) }
                    continue
                }
                if o.yaphala, nxt == virama, i + 1 < n, off(i + 1) == 0x2F, !["r", "sh", "y"].contains(r) {
                    i += 2
                    units[units.count - 1].roman = doubled[r] ?? (r + r)
                    nxt = i < n ? off(i) : -1
                    if let s = o.sign[nxt] { i += 1; units.append(Unit(kind: .vowel, roman: s)) } else { units.append(Unit(kind: .vowel, roman: o.inherent, schwa: 2)) }
                    continue
                }
                if nxt == virama { i += 1; continue }
                if let s = o.sign[nxt] { i += 1; units.append(Unit(kind: .vowel, roman: s)) } else { units.append(Unit(kind: .vowel, roman: o.inherent, schwa: 1)) }
            } else if let v = o.vow[d] {
                i += 1; units.append(Unit(kind: .vowel, roman: v))
            } else if d == chand {
                i += 1; if !o.chandSilent { units.append(Unit(kind: .nasal)) }
            } else if d == anus || (lang == "pa" && d == 0x70) {
                i += 1; units.append(Unit(kind: .nasal))
            } else if d == visarga {
                i += 1; units.append(Unit(kind: .consonant, roman: "h"))
            } else if (0x66...0x6F).contains(d) {
                i += 1; units.append(Unit(kind: .digit, roman: String(d - 0x66)))
            } else if d == 0x71 && lang == "pa" {
                i += 1; units.append(Unit(kind: .addak))
            } else if lang == "ml", (0x7A...0x7F).contains(d) {
                i += 1; units.append(Unit(kind: .consonant, roman: chillu[d]!)); units.append(Unit(kind: .vowel, roman: ""))
            } else { i += 1 }
        }

        if o.tamilVoicing {
            var voice = voiceBase; voice[0x24] = o.thVoiced
            for k in 0..<units.count {
                let x = units[k]
                guard x.kind == .consonant, x.hasOff, voice[x.off] != nil, k != 0 else { continue }
                guard k + 1 < units.count, units[k + 1].kind == .vowel else { continue }
                let prev = units[k - 1]
                if prev.kind == .vowel || (prev.kind == .consonant && prev.hasOff && nasals.contains(prev.off) && prev.off != x.off) {
                    units[k].roman = voice[x.off]!
                    if prev.kind == .consonant, prev.off == 0x1E, x.off == 0x1A { units[k].roman = "j" }
                    if prev.kind == .consonant, prev.off == 0x19, x.off == 0x15 { units[k - 1].roman = "n" }
                }
            }
        }
        for k in 0..<units.count where units[k].kind == .consonant && units[k].hasOff && !units[k].dotted {
            switch units[k].off {
            case 0x1F: if units[k].roman != "d" { units[k].roman = o.retro[0] }
            case 0x20: units[k].roman = o.retro[1]
            case 0x21: units[k].roman = o.retro[2]
            case 0x22: units[k].roman = o.retro[3]
            default: break
            }
        }
        if o.mlPairs {
            var k = 0
            while k + 1 < units.count {
                let u1 = units[k], u2 = units[k + 1]
                if u1.kind == .consonant, u2.kind == .consonant, u1.hasOff, u2.hasOff {
                    let pair = (u1.off, u2.off)
                    if pair == (0x24, 0x24) || pair == (0x1A, 0x1A) || pair == (0x19, 0x19) { units.remove(at: k); continue }
                    if pair == (0x28, 0x31) { units[k + 1].roman = "t" }
                    if pair == (0x31, 0x31) { units[k].roman = "t"; units[k + 1].roman = "t" }
                }
                k += 1
            }
            if !o.viramaFinal.isEmpty, let last = units.last, last.kind == .consonant, let lastCp = cps.last, lastCp - o.base == virama {
                units.append(Unit(kind: .vowel, roman: o.viramaFinal))
            }
        }
        if lang == "ta" {
            var k = 0
            while k + 1 < units.count {
                if units[k].kind == .consonant, units[k + 1].kind == .consonant, units[k].hasOff, units[k + 1].hasOff, units[k].off == 0x31, units[k + 1].off == 0x31 {
                    units[k].roman = "t"; units[k + 1].roman = "r"
                }
                k += 1
            }
        }
        if lang == "pa" {
            var k = 1
            while k < units.count {
                if units[k].kind == .vowel, units[k - 1].kind == .vowel, ["aa", "a"].contains(units[k].roman), ["i", "e"].contains(units[k - 1].roman) { units[k].roman = "ya" }
                k += 1
            }
        }

        if o.schwa == .hindi || o.schwa == .bengali {
            let m = units.count
            if m >= 2, let last = units.last, last.kind == .vowel, last.schwa != 0 {
                let hasOther = units[0..<(m - 1)].contains { $0.kind == .vowel }
                var keep = o.conjFinalKeep && m >= 3 && units[m - 3].kind == .consonant && units[m - 2].kind == .consonant && ["r", "y"].contains(units[m - 2].roman)
                if o.schwa == .bengali {
                    var lastVowel: Unit?
                    if hasOther { lastVowel = units[0..<(m - 1)].last { $0.kind == .vowel } }
                    keep = last.schwa == 2 || (o.bnFinal == .high && lastVowel != nil && ["i", "u"].contains(lastVowel!.roman)) || o.bnFinal == .always
                }
                if last.schwa == 2 { keep = true }
                if hasOther && !keep { units.removeLast() }
            }
            func can(_ i: Int) -> Bool {
                guard units[i].kind == .vowel, units[i].schwa != 0, units[i - 1].kind == .consonant, units[i - 2].kind == .vowel else { return false }
                let j = i + 1
                return j < units.count && units[j].kind == .consonant && j + 1 < units.count && units[j + 1].kind == .vowel
            }
            var k = units.count - 2
            while k >= 2 && (o.schwa != .bengali || o.medial) {
                if can(k) { units.remove(at: k) }
                k -= 1
            }
        }

        var s = ""
        for (k, x) in units.enumerated() {
            switch x.kind {
            case .consonant, .vowel, .digit: s += x.roman
            case .addak:
                let nxt = k + 1 < units.count && units[k + 1].kind == .consonant ? units[k + 1].roman : ""
                s += ["kh", "gh", "th", "dh", "bh", "jh", "ph"].contains(nxt) ? String(nxt.first!) : nxt
            case .nasal:
                let nxt = k + 1 < units.count && units[k + 1].kind == .consonant ? units[k + 1].roman : ""
                let last = k == units.count - 1
                switch o.nasalRule {
                case .dravidian: s += (last || nxt.isEmpty || "pbmvyrlsh".contains(nxt.first!)) ? "m" : "n"
                case .fixed: s += o.nasalFinal
                case .hindi: s += (!nxt.isEmpty && "pbm".contains(nxt.first!)) ? "m" : o.nasalFinal
                }
            }
        }
        return s
    }
}
