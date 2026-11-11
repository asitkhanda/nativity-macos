import Foundation

/// A stretch of text written in one writing system.
struct ScriptRun: Equatable {
    let script: Script
    let text: String
}

/// What the writing in a piece of text says about its language, and where speakers switched between writing systems.
///
/// This is deliberately honest about what it cannot do: a script tells the language when only one language uses it (Odia,
/// Tamil, Telugu...), but Devanagari is shared by Hindi, Marathi, Nepali and about thirty more, and Latin by English and many
/// tribal languages. For those the answer is a list of candidates, never a single confident guess.
enum TextLanguage {
    /// Splits text where the writing system changes. Spaces, digits and punctuation stay with the run they sit in, so a Hindi
    /// sentence with an English word comes back as Devanagari, Latin, Devanagari.
    static func runs(_ text: String) -> [ScriptRun] {
        var out: [ScriptRun] = []
        var current = ""
        var currentScript: Script?
        var pending = ""                       // neutral characters waiting to see which side they belong to
        for u in text.unicodeScalars {
            if let s = Script.of(u) {
                if currentScript == nil || currentScript == s { current += pending; pending = ""; current.unicodeScalars.append(u); currentScript = s }
                else {
                    // The writing system changed: the neutral gap goes with the new run, so a trailing "।" or space stays tidy.
                    out.append(ScriptRun(script: currentScript!, text: current))
                    current = pending; pending = ""; current.unicodeScalars.append(u); currentScript = s
                }
            } else {
                pending.unicodeScalars.append(u)
            }
        }
        current += pending
        if let s = currentScript, !current.isEmpty { out.append(ScriptRun(script: s, text: current)) }
        return out
    }

    /// Whether two or more writing systems each carry a real share of the letters (not a stray word or two).
    static func isMixed(_ text: String, minimumShare: Double = 0.15) -> Bool {
        let h = Script.histogram(text)
        let total = Double(h.reduce(0) { $0 + $1.count })
        guard total > 0 else { return false }
        return h.filter { Double($0.count) / total >= minimumShare }.count >= 2
    }

    enum Certainty { case certain, ambiguous }
    struct Guess: Equatable {
        let candidates: [String]               // app language ids, most likely first
        let certainty: Certainty
        let script: Script
    }

    /// The languages the text could be in, judged only from its writing system. `preferred` (usually the language the person
    /// set) goes first when it is among the candidates.
    static func guess(_ text: String, preferred: String? = nil) -> Guess? {
        guard let script = Script.dominant(text) else { return nil }
        var ids = Languages.all.map(\.id).filter { Capabilities.script(of: $0) == script }
        if let p = preferred, let i = ids.firstIndex(of: p) { ids.remove(at: i); ids.insert(p, at: 0) }
        guard !ids.isEmpty else { return nil }
        // Odia script is used by Odia and Sambalpuri; only the main language counts as a firm answer here.
        let firm = ids.count == 1
        return Guess(candidates: ids, certainty: firm ? .certain : .ambiguous, script: script)
    }
}
