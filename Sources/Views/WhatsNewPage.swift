import SwiftUI

/// One version's entry in `CHANGELOG.md`: its date, and its changes grouped under Added, Changed, Fixed and Removed.
struct ChangelogEntry: Identifiable {
    struct Group: Identifiable { let title: String; var items: [String]; var id: String { title } }
    let version: String
    let date: Date?
    var groups: [Group]
    var id: String { version }
}

/// Reads the changelog that ships inside the app (the same `CHANGELOG.md` kept in the repository), newest version first.
/// "Unreleased" is skipped: it is what is coming, not what the person has.
enum Changelog {
    static func load() -> [ChangelogEntry] {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }

    static func parse(_ text: String) -> [ChangelogEntry] {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"; stamp.locale = Locale(identifier: "en_US_POSIX")
        var entries: [ChangelogEntry] = []
        var inEntry = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .newlines)
            if line.hasPrefix("## [") {
                let inner = line.dropFirst(4)
                guard let close = inner.firstIndex(of: "]") else { continue }
                let version = String(inner[..<close])
                inEntry = version.first?.isNumber == true
                if inEntry {
                    let date = inner[inner.index(after: close)...].trimmingCharacters(in: CharacterSet(charactersIn: " -")).isEmpty ? nil
                        : stamp.date(from: inner[inner.index(after: close)...].trimmingCharacters(in: CharacterSet(charactersIn: " -")))
                    entries.append(ChangelogEntry(version: version, date: date, groups: []))
                }
            } else if inEntry, line.hasPrefix("### ") {
                entries[entries.count - 1].groups.append(.init(title: String(line.dropFirst(4)), items: []))
            } else if inEntry, line.hasPrefix("- "), !entries[entries.count - 1].groups.isEmpty {
                entries[entries.count - 1].groups[entries[entries.count - 1].groups.count - 1].items.append(String(line.dropFirst(2)))
            } else if inEntry, line.hasPrefix("  "), let g = entries.last?.groups.last, !g.items.isEmpty {
                // A bullet that carries on onto the next line.
                entries[entries.count - 1].groups[entries[entries.count - 1].groups.count - 1].items[g.items.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else if inEntry, !line.isEmpty, !line.hasPrefix("["), entries.last?.groups.isEmpty == true {
                // Plain text under a version (the first release has no list): kept as one note.
                entries[entries.count - 1].groups.append(.init(title: "", items: [line]))
            }
        }
        return entries
    }
}

/// About, What's new: what changed in each version, newest first.
struct WhatsNewPage: View {
    private let entries = Changelog.load()

    var body: some View {
        NvPage(title: "What's new", subtitle: "Version \(AppInfo.version)") {
            if entries.isEmpty {
                Text("The list of changes is not available.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
            }
            // No card around a version: the words sit on the page, one version after another, with a hairline between.
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { NvDivider(inset: 0).padding(.vertical, 4) }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text("Version \(entry.version)").font(.nv(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                        if entry.version == AppInfo.version { NvChip(label: "Installed", dot: false) }
                        Spacer(minLength: 8)
                        if let date = entry.date {
                            Text(date.formatted(.dateTime.day().month(.wide).year())).font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                        }
                    }
                    ForEach(entry.groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            if !group.title.isEmpty {
                                Text(group.title).font(.nv(size: 12, weight: .semibold)).foregroundStyle(Color.nvMuted)
                            }
                            ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    if !group.title.isEmpty { Text("•").foregroundStyle(Color.nvMuted) }
                                    Text(Self.styled(item)).font(.nv(size: 13)).foregroundStyle(Color.nvInk.opacity(0.9))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A bullet's `code` and **bold** drawn as such.
    private static func styled(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
