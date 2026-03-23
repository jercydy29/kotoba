import SwiftUI

struct FavoritesView: View {
    @StateObject private var store = FavoritesStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab = 0

    private var cardMaterial: AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(.systemBackground).opacity(0.85))
    }

    var body: some View {
        NavigationView {
            ZStack {
                backgroundGradient.ignoresSafeArea()

                VStack(spacing: 0) {
                    Picker("Tab", selection: $selectedTab) {
                        Text("Sentences").tag(0)
                        Text("Words").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    if selectedTab == 0 {
                        sentencesTab
                    } else {
                        wordsTab
                    }
                }
            }
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vermillion)
                }
            }
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [
                    Color(red: 0.09, green: 0.07, blue: 0.06),
                    Color(red: 0.06, green: 0.05, blue: 0.04),
                    Color(red: 0.04, green: 0.03, blue: 0.03)
                ]
                : [
                    Color(red: 0.97, green: 0.95, blue: 0.93),
                    Color(red: 0.95, green: 0.93, blue: 0.90),
                    Color(red: 0.93, green: 0.91, blue: 0.88)
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Sentences Tab

    private var sentencesTab: some View {
        Group {
            if store.translations.isEmpty {
                emptyState(
                    icon: "heart.text.square",
                    message: "No saved sentences yet"
                )
            } else {
                List {
                    ForEach(store.translations) { translation in
                        SentenceCardRow(translation: translation)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeTranslation(translation)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Words Tab

    private var wordsTab: some View {
        Group {
            if store.words.isEmpty {
                emptyState(
                    icon: "character.book.closed",
                    message: "No saved words yet"
                )
            } else {
                List {
                    ForEach(store.words) { savedWord in
                        wordRow(savedWord)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeWord(savedWord)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func wordRow(_ savedWord: SavedWord) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(savedWord.word)
                .font(.custom("FiraCode-Bold", size: 16))
                .foregroundColor(.primary)

            if !savedWord.reading.isEmpty {
                Text("  \(savedWord.reading)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if !savedWord.meaning.isEmpty {
                Text(savedWord.meaning)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.vermillion.opacity(0.8))
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Empty State

    private func emptyState(icon: String, message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundColor(.secondary.opacity(0.3))
            Text(message)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.secondary.opacity(0.5))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Sentence Card Row

private struct SentenceCardRow: View {
    let translation: SavedTranslation
    @State private var isExpanded = false
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @Environment(\.colorScheme) private var colorScheme

    private var cardMaterial: AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(.systemBackground).opacity(0.85))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header — always visible
            VStack(alignment: .leading, spacing: 4) {
                Text(translation.sourceText)
                    .font(.custom("FiraCode-Regular", size: 14))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !isExpanded {
                    Text(japanesePreview)
                        .font(.custom("FiraCode-Regular", size: 13))
                        .foregroundColor(.sakura)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            // Expanded content
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                        .opacity(0.15)
                        .padding(.top, 8)

                    ForEach(filteredSections, id: \.title) { section in
                        expandedSection(section)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                isExpanded.toggle()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func expandedSection(_ section: (title: String, content: String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(accentColor(for: section.title))

            Text(section.content)
                .font(.custom("FiraCode-Regular", size: 14))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private var japanesePreview: String {
        let text = translation.translatedText
        let japaneseMarker = "🇯🇵 Japanese:"
        let nextMarkers = ["📖 How to Read:", "📝 Vocabulary:"]

        guard let startRange = text.range(of: japaneseMarker) else { return "" }
        let contentStart = startRange.upperBound

        var contentEnd = text.endIndex
        for marker in nextMarkers {
            if let nextRange = text.range(of: marker, range: contentStart..<text.endIndex) {
                contentEnd = nextRange.lowerBound
                break
            }
        }

        return String(text[contentStart..<contentEnd])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedSections: [(title: String, content: String)] {
        let text = translation.translatedText
        let markers = ["✓ Corrected English:", "🇯🇵 Japanese:", "📖 How to Read:", "📝 Vocabulary:"]
        var sections: [(title: String, content: String)] = []

        for (i, marker) in markers.enumerated() {
            guard let startRange = text.range(of: marker) else { continue }
            let contentStart = startRange.upperBound
            let contentEnd: String.Index
            if i + 1 < markers.count, let nextRange = text.range(of: markers[i + 1]) {
                contentEnd = nextRange.lowerBound
            } else {
                contentEnd = text.endIndex
            }
            let content = text[contentStart..<contentEnd]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty {
                sections.append((title: marker, content: content))
            }
        }

        if sections.isEmpty && !text.isEmpty {
            sections.append((
                title: "Translation",
                content: text.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        return sections
    }

    private var filteredSections: [(title: String, content: String)] {
        parsedSections.filter { section in
            if !showCorrectedEnglish && section.title.contains("Corrected English") {
                return false
            }
            return true
        }
    }

    private func accentColor(for title: String) -> Color {
        if title.contains("English") { return .jade }
        if title.contains("Japanese") || title.contains("🇯🇵") { return .sakura }
        if title.contains("Read") || title.contains("📖") { return .amber }
        if title.contains("Vocabulary") || title.contains("📝") { return .vermillion }
        return .vermillion
    }
}

#Preview {
    FavoritesView()
        .preferredColorScheme(.dark)
}
