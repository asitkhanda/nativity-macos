# Roman lexicons

`lexicon_<lang>.tsv`: English words borrowed into each Indian language, spelled the way people spell them in English letters. One entry per line: `native<TAB>roman`. Stored in `Sources/Resources/Roman/`. Read lazily, one language at a time, by `IndicRoman` (`Sources/Core/Roman/IndicRoman.swift`).

These were generated from the romanisation benchmark (`project/benchmarks/roman-translit/gen_swift.py`, outside this repository). The `.tsv` files are now the source of truth: edit them directly.
