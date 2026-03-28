import SwiftUI

struct WordDetailView: View {
    let initialWord: String
    let initialReading: String
    @Binding var isPresented: Bool

    @StateObject private var favorites = FavoritesStore.shared
    @State private var jishoWord: JishoWord?
    @State private var viewState: ViewState = .loading
    @State private var currentSearchWord: String = ""
    @State private var cardAppeared = false
    @Environment(\.colorScheme) private var colorScheme

    enum ViewState {
        case loading
        case loaded
        case notFound
        case error
    }

    var body: some View {
        ZStack {
            // Backdrop — blur + dim, tap to dismiss
            if cardAppeared {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(0.25))
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { dismissCard() }
            }

            // Floating card
            VStack(spacing: 0) {
                // Drag handle
                Capsule()
                    .fill(Color.secondary.opacity(0.4))
                    .frame(width: 36, height: 5)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                // Close button row
                HStack {
                    Spacer()
                    Button { dismissCard() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(.secondary.opacity(0.6))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

                // Content
                Group {
                    switch viewState {
                    case .loading:
                        loadingView
                    case .loaded:
                        if let word = jishoWord {
                            detailContent(word)
                        }
                    case .notFound:
                        notFoundView
                    case .error:
                        errorView
                    }
                }
            }
            .frame(maxHeight: UIScreen.main.bounds.height * 0.65)
            .background(
                colorScheme == .dark
                    ? AnyShapeStyle(Color(.systemGray6))
                    : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                in: RoundedRectangle(cornerRadius: 24)
            )
            .shadow(color: .black.opacity(0.2), radius: 20, y: 10)
            .padding(.horizontal, 16)
            .offset(y: cardAppeared ? 0 : UIScreen.main.bounds.height)
            .gesture(
                DragGesture()
                    .onEnded { value in
                        if value.translation.height > 120 {
                            dismissCard()
                        }
                    }
            )
        }
        .onAppear {
            currentSearchWord = initialWord
            fetchWord(initialWord)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    cardAppeared = true
                }
            }
        }
    }

    private func dismissCard() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            cardAppeared = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            isPresented = false
        }
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)
            Text("Looking up \(currentSearchWord)...")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private var notFoundView: some View {
        VStack(spacing: 12) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Word not found in Jisho")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
            Text(currentSearchWord)
                .font(.system(size: 14))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Couldn't reach Jisho")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
            Button("Retry") {
                fetchWord(currentSearchWord)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.vermillion, in: Capsule())
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    // MARK: - Detail Content

    private func detailContent(_ word: JishoWord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection(word)
                Divider().opacity(0.2)
                definitionsSection(word)

                if !word.relatedWords.isEmpty {
                    Divider().opacity(0.2)
                    relatedWordsSection(word)
                }

                Divider().opacity(0.2)
                footerSection(word)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Header

    private func headerSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.word)
                    .font(.system(size: 28, weight: .bold))

                if !word.reading.isEmpty && word.reading != word.word {
                    Text(word.reading)
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    let meaning = word.senses.first?.definitions.first ?? ""
                    favorites.toggleWord(word: word.word, reading: word.reading, meaning: meaning)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: favorites.isWordSaved(word: word.word, reading: word.reading) ? "heart.fill" : "heart")
                        .font(.system(size: 20))
                        .foregroundColor(favorites.isWordSaved(word: word.word, reading: word.reading) ? .vermillion : .secondary.opacity(0.5))
                }
            }

            HStack(spacing: 8) {
                if let jlpt = word.jlptLevel {
                    tagBadge(jlpt, color: .vermillion)
                }

                if let pos = word.senses.first?.partsOfSpeech.first {
                    tagBadge(pos, color: .secondary)
                }

                if word.isCommon {
                    tagBadge("Common", color: .jade)
                }
            }
        }
    }

    private func tagBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Definitions

    private func definitionsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Definitions")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)

            ForEach(Array(word.senses.enumerated()), id: \.offset) { index, sense in
                VStack(alignment: .leading, spacing: 4) {
                    if !sense.partsOfSpeech.isEmpty {
                        Text(sense.partsOfSpeech.joined(separator: ", "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.7))
                    }

                    Text("\(circledNumber(index + 1))  \(sense.definitions.joined(separator: "; "))")
                        .font(.system(size: 15))
                        .foregroundColor(.primary)
                }
            }
        }
    }

    private func circledNumber(_ n: Int) -> String {
        let circled = ["①","②","③","④","⑤","⑥","⑦","⑧","⑨","⑩"]
        return n <= circled.count ? circled[n - 1] : "\(n)."
    }

    // MARK: - Related Words

    private func relatedWordsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Related Words")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)

            FlowLayout(spacing: 8) {
                ForEach(word.relatedWords, id: \.self) { related in
                    Button {
                        currentSearchWord = related
                        fetchWord(related)
                    } label: {
                        Text(related)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.vermillion)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.vermillion.opacity(0.1), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Footer

    private func footerSection(_ word: JishoWord) -> some View {
        let slug = word.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word.slug
        return HStack {
            Spacer()
            if let url = URL(string: "https://jisho.org/word/\(slug)") {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Text("Open in Jisho")
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(.vermillion)
                }
            }
            Spacer()
        }
    }

    // MARK: - Fetch

    private func fetchWord(_ searchWord: String) {
        viewState = .loading
        jishoWord = nil
        Task {
            let result = await JishoService.shared.lookup(searchWord)
            await MainActor.run {
                switch result {
                case .success(let word):
                    jishoWord = word
                    viewState = .loaded
                case .failure(let error):
                    switch error {
                    case .notFound:
                        viewState = .notFound
                    case .cancelled:
                        break
                    default:
                        viewState = .error
                    }
                }
            }
        }
    }
}
