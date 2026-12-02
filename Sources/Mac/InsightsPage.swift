import SwiftUI

/// Insights: local usage analytics across Voice typing, Transcribe, and Meetings.
struct InsightsPage: View {
    @State private var period: StatsPeriod = .week
    @State private var stats = UsageStats.compute()

    var body: some View {
        let p = stats[period]
        NvPage(title: "Insights", subtitle: "Your local speaking activity on this Mac") {
            Picker("Timeframe", selection: $period) {
                ForEach(StatsPeriod.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if !stats.hasData {
                emptyState
            } else {
                heroCard(p)
                streakCard
                featuresCard(p)
                languagesCard(p)
            }
        }
        .onAppear { stats = UsageStats.compute() }
    }

    private var emptyState: some View {
        NvSection {
            VStack(spacing: 12) {
                NvIcon(name: "chart.bar", size: 32)
                    .foregroundStyle(Color.nvAccentText)
                Text("No speaking activity yet")
                    .font(.nv(size: 17, weight: .semibold))
                Text("Dictate into any app, transcribe audio, or record a meeting to see your words, streaks, and time saved here.")
                    .font(.nv(size: 14))
                    .foregroundStyle(Color.nvMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 20)
        }
    }

    private func heroCard(_ p: UsageStats.Period) -> some View {
        NvSection(title: period.title) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(p.words.formatted())
                        .font(.nv(size: 38, weight: .bold))
                        .tracking(-1)
                    Text("words")
                        .font(.nv(size: 16, weight: .medium))
                        .foregroundStyle(Color.nvMuted)
                    Spacer()
                    if p.previousWords > 0 {
                        let diff = p.words - p.previousWords
                        let pct = Int((Double(diff) / Double(p.previousWords) * 100).rounded())
                        Text("\(pct >= 0 ? "+" : "")\(pct)% vs prior")
                            .font(.nv(size: 12, weight: .semibold))
                            .foregroundStyle(pct >= 0 ? Color.nvAccentText : Color.nvMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.nvTint, in: .capsule)
                    }
                }

                NvDivider(inset: 0)

                HStack(spacing: 24) {
                    metricPill(label: "Time saved", value: p.minutesSaved >= 60 ? String(format: "%.1f hr", Double(p.minutesSaved) / 60) : "\(p.minutesSaved) min")
                    metricPill(label: "Average pace", value: p.averageWPM.map { "\($0) wpm" } ?? "—")
                    metricPill(label: "Most used", value: p.topFeature?.rawValue ?? "—")
                    Spacer()
                }
            }
            .padding(20)
        }
    }

    private func metricPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.nv(size: 12))
                .foregroundStyle(Color.nvMuted)
            Text(value)
                .font(.nv(size: 17, weight: .semibold))
        }
    }

    private var streakCard: some View {
        NvSection(title: "Consistency · Last 28 days") {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 24) {
                    metricPill(label: "Current streak", value: "\(stats.currentStreak) \(stats.currentStreak == 1 ? "day" : "days")")
                    metricPill(label: "Longest streak", value: "\(stats.longestStreak) \(stats.longestStreak == 1 ? "day" : "days")")
                    metricPill(label: "Active days", value: "\(stats.activeDays) of 28")
                    Spacer()
                }

                let maxDay = max(1, stats.heatmap.max() ?? 1)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(Array(stats.heatmap.enumerated()), id: \.offset) { _, count in
                        let level = count == 0 ? 0.0 : max(0.22, min(1.0, Double(count) / Double(maxDay)))
                        RoundedRectangle(cornerRadius: 5)
                            .fill(count == 0 ? Color.nvControl : Color.accent600.opacity(level))
                            .frame(height: 18)
                    }
                }
            }
            .padding(20)
        }
    }

    private func featuresCard(_ p: UsageStats.Period) -> some View {
        let total = max(1, p.words)
        let items: [(UsageStats.Feature, Int)] = [
            (.dictation, p.featureWords[.dictation] ?? 0),
            (.transcribe, p.featureWords[.transcribe] ?? 0),
        ]
        return NvSection(title: "By mode", footer: "\(stats.offlineSessions) of \(stats.totalSessions) sessions processed offline on this Mac.") {
            VStack(spacing: 14) {
                ForEach(items, id: \.0) { feature, words in
                    let fraction = Double(words) / Double(total)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(feature.rawValue)
                                .font(.nv(size: 14, weight: .medium))
                            Spacer()
                            Text("\(words.formatted()) words")
                                .font(.nv(size: 13))
                                .foregroundStyle(Color.nvMuted)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.nvControl)
                                Capsule().fill(Color.accent600)
                                    .frame(width: max(words > 0 ? 6 : 0, geo.size.width * fraction))
                            }
                        }
                        .frame(height: 7)
                    }
                }
            }
            .padding(20)
        }
    }

    private func languagesCard(_ p: UsageStats.Period) -> some View {
        let total = max(1, p.words)
        return NvSection(title: "Languages") {
            if p.languages.isEmpty {
                Text("No language entries for this period.")
                    .font(.nv(size: 14))
                    .foregroundStyle(Color.nvMuted)
                    .padding(20)
            } else {
                VStack(spacing: 12) {
                    let top = Array(p.languages.prefix(6))
                    ForEach(top.indices, id: \.self) { index in
                        let item = top[index]
                        if index > 0 { NvDivider(inset: 0) }
                        HStack {
                            Text(Locale.current.localizedString(forLanguageCode: item.id) ?? item.id)
                                .font(.nv(size: 14, weight: .medium))
                            Spacer()
                            let pct = Int((Double(item.words) / Double(total) * 100).rounded())
                            Text("\(item.words.formatted()) words · \(pct)%")
                                .font(.nv(size: 13))
                                .foregroundStyle(Color.nvMuted)
                        }
                    }
                }
                .padding(20)
            }
        }
    }
}
