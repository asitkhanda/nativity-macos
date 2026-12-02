import Foundation

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month", year = "Year"
    var id: String { rawValue }
    var title: String { "WORDS THIS \(rawValue.uppercased())" }
}

/// On-device usage analytics computed from saved transcripts, meetings, and voice typing history.
struct UsageStats: Equatable {
    enum Feature: String { case dictation = "Voice Typing", transcribe = "Transcribe", meetings = "Meetings" }

    struct Period: Equatable {
        var buckets: [Int]
        var previousWords = 0
        var languages: [LanguageWords] = []
        var topFeature: Feature?
        var featureUses: [Feature: Int] = [:]
        var featureWords: [Feature: Int] = [:]
        var timedWords = 0
        var timedSeconds = 0.0
        var words: Int { buckets.reduce(0, +) }
        var minutesSaved: Int { words > 0 ? max(1, Int((Double(words) / 40.0).rounded())) : 0 }
        var averageWPM: Int? {
            guard timedSeconds >= 10, timedWords > 0 else { return nil }
            return Int((Double(timedWords) / (timedSeconds / 60.0)).rounded())
        }
    }
    struct LanguageWords: Equatable { let id: String; let words: Int }

    var periods: [StatsPeriod: Period] = [
        .week: Period(buckets: Array(repeating: 0, count: 7)),
        .month: Period(buckets: Array(repeating: 0, count: 30)),
        .year: Period(buckets: Array(repeating: 0, count: 12)),
    ]
    var hasData = false
    var heatmap: [Int] = Array(repeating: 0, count: 28)
    var currentStreak = 0
    var longestStreak = 0
    var activeDays = 0
    var totalSessions = 0
    var offlineSessions = 0
    var totalWordsAllTime = 0
    var distinctLanguages = 0

    subscript(_ p: StatsPeriod) -> Period { periods[p]! }

    static func words(in text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    private static func age(of date: Date, in period: StatsPeriod, now: Date, cal: Calendar) -> Int {
        switch period {
        case .week, .month:
            return cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? Int.max
        case .year:
            return cal.dateComponents([.month], from: cal.date(from: cal.dateComponents([.year, .month], from: date))!,
                                      to: cal.date(from: cal.dateComponents([.year, .month], from: now))!).month ?? Int.max
        }
    }

    @MainActor
    static func compute(now: Date = Date()) -> UsageStats {
        let transcripts = TranscriptStore.shared.all()
        let dictations = DictationController.shared.history
        return compute(transcripts: transcripts, dictations: dictations, now: now)
    }

    static func compute(transcripts: [SavedTranscript], dictations: [DictationRecord], now: Date = Date()) -> UsageStats {
        var stats = UsageStats()
        let cal = Calendar.current
        var perLanguage: [StatsPeriod: [String: Int]] = [:]
        var counts: [StatsPeriod: [Feature: Int]] = [:]
        var activeDayStarts: Set<Date> = []
        var allLanguages: Set<String> = []
        let offlineEngines: Set<String> = ["shruti", "indicconformer", "sravaani", "apple", "parakeet", "quick", "accurate", "english"]

        func markActivity(_ date: Date, weight: Int) {
            let day = cal.startOfDay(for: date)
            activeDayStarts.insert(day)
            let daysAgo = cal.dateComponents([.day], from: day, to: cal.startOfDay(for: now)).day ?? Int.max
            if daysAgo >= 0 && daysAgo < 28 {
                stats.heatmap[27 - daysAgo] += max(1, weight)
            }
        }

        func place(_ date: Date, words: Int = 0, language: String? = nil, feature: Feature, uses: Int = 1, duration: Double = 0) {
            for period in StatsPeriod.allCases {
                let size = stats.periods[period]!.buckets.count
                let a = age(of: date, in: period, now: now, cal: cal)
                if a >= 0 && a < size {
                    stats.periods[period]!.buckets[size - 1 - a] += words
                    if let language, words > 0 { perLanguage[period, default: [:]][language, default: 0] += words }
                    counts[period, default: [:]][feature, default: 0] += uses
                    stats.periods[period]!.featureUses[feature, default: 0] += uses
                    stats.periods[period]!.featureWords[feature, default: 0] += words
                    if duration > 0 && words > 0 {
                        stats.periods[period]!.timedWords += words
                        stats.periods[period]!.timedSeconds += duration
                    }
                } else if a >= size && a < size * 2 {
                    stats.periods[period]!.previousWords += words
                }
            }
        }

        for d in dictations {
            stats.hasData = true
            let n = words(in: d.text)
            stats.totalSessions += 1
            stats.offlineSessions += 1
            stats.totalWordsAllTime += n
            allLanguages.insert(d.language)
            markActivity(d.date, weight: n)
            place(d.date, words: n, language: d.language, feature: .dictation)
        }

        for t in transcripts {
            stats.hasData = true
            let n = t.segments.reduce(0) { $0 + words(in: $1.text) }
            let starts = t.segments.compactMap(\.start)
            let ends = t.segments.compactMap(\.end)
            let duration = (starts.min() != nil && ends.max() != nil && ends.max()! > starts.min()!) ? (ends.max()! - starts.min()!) : 0
            stats.totalSessions += 1
            if offlineEngines.contains(t.engine.lowercased()) { stats.offlineSessions += 1 }
            stats.totalWordsAllTime += n
            allLanguages.insert(t.language)
            markActivity(t.date, weight: n)
            place(t.date, words: n, language: t.language, feature: t.isMeeting ? .meetings : .transcribe, duration: duration)
        }

        stats.activeDays = activeDayStarts.count
        stats.distinctLanguages = allLanguages.count

        let sortedDays = activeDayStarts.sorted()
        var bestStreak = 0
        var run = 0
        var prevDay: Date?
        for day in sortedDays {
            if let prev = prevDay, cal.dateComponents([.day], from: prev, to: day).day == 1 {
                run += 1
            } else {
                run = 1
            }
            bestStreak = max(bestStreak, run)
            prevDay = day
        }
        stats.longestStreak = bestStreak

        let today = cal.startOfDay(for: now)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        if activeDayStarts.contains(today) || activeDayStarts.contains(yesterday) {
            var cursor = activeDayStarts.contains(today) ? today : yesterday
            var cur = 0
            while activeDayStarts.contains(cursor) {
                cur += 1
                cursor = cal.date(byAdding: .day, value: -1, to: cursor)!
            }
            stats.currentStreak = cur
        }

        for period in StatsPeriod.allCases {
            stats.periods[period]!.languages = (perLanguage[period] ?? [:]).sorted { $0.value > $1.value }.prefix(5).map { LanguageWords(id: $0.key, words: $0.value) }
            var best: (Feature, Int)?
            for f in [Feature.dictation, .transcribe, .meetings] {
                let n = counts[period]?[f] ?? 0
                if n > (best?.1 ?? 0) { best = (f, n) }
            }
            stats.periods[period]!.topFeature = best?.0
        }
        return stats
    }
}
