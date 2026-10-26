import XCTest
@testable import AudioTranscriber

final class DictionaryDatabaseSearchTests: XCTestCase {
    private func makeDatabase() throws -> DictionaryDatabase {
        let bundle = Bundle(for: Self.self)
        guard let databaseURL = bundle.url(forResource: "dictionary", withExtension: "db") else {
            XCTFail("dictionary.db missing from test bundle")
            throw NSError(domain: "DictionaryDatabaseSearchTests", code: 1)
        }
        return try DictionaryDatabase(databaseURL: databaseURL)
    }

    private func firstIndices(in results: [JishoWord]) -> [String: Int] {
        var indices: [String: Int] = [:]
        for (index, word) in results.enumerated() where indices[word.word] == nil {
            indices[word.word] = index
        }
        return indices
    }

    private func topWordSummary(_ results: [JishoWord], limit: Int = 8) -> String {
        results.prefix(limit).map { "\($0.word)【\($0.reading)】(\($0.senses.first?.definitions.first ?? "-"))" }.joined(separator: ", ")
    }

    private func makeWord(
        word: String,
        reading: String,
        otherForms: [JishoWord.OtherForm] = []
    ) -> JishoWord {
        JishoWord(
            slug: word,
            word: word,
            reading: reading,
            isCommon: true,
            jlptLevel: nil,
            senses: [
                JishoWord.Sense(
                    definitions: ["test definition"],
                    partsOfSpeech: [],
                    info: []
                )
            ],
            relatedWords: [],
            otherForms: otherForms
        )
    }

    func testApplePrefersCommonFruitEntryAheadOfRareReading() throws {
        let database = try makeDatabase()
        let results = database.search("apple")
        let normalAppleIndex = results.firstIndex { $0.word == "林檎" && $0.reading == "りんご" }
        let rareAppleIndex = results.firstIndex { $0.word == "林檎" && $0.reading == "りゅうごう" }

        XCTAssertEqual(results.first?.word, "林檎", "Top results: \(topWordSummary(results))")
        XCTAssertEqual(results.first?.reading, "りんご", "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(
            try XCTUnwrap(normalAppleIndex, "Top results: \(topWordSummary(results))"),
            try XCTUnwrap(rareAppleIndex, "Top results: \(topWordSummary(results))"),
            "Expected common 林檎【りんご】 ahead of rare 林檎【りゅうごう】. Top results: \(topWordSummary(results))"
        )
    }

    func testVocabularyDetailContextUsesGeneratedPageForPartialDictionaryMatch() {
        let context = VocabularyDetailContext(
            word: "こだわりが強い",
            reading: "こだわりがつよい",
            meaning: "to be very particular; to be picky"
        )
        let partialMatch = makeWord(word: "こだわり", reading: "こだわり")

        XCTAssertTrue(context.shouldUseGeneratedDetail(resolvedWord: partialMatch))
    }

    func testVocabularyDetailContextKeepsExactDictionaryMatch() {
        let context = VocabularyDetailContext(
            word: "汗をかく",
            reading: "あせをかく",
            meaning: "to sweat"
        )
        let exactMatch = makeWord(
            word: "汗をかく",
            reading: "あせをかく",
            otherForms: [
                JishoWord.OtherForm(word: "汗を掻く", reading: "あせをかく")
            ]
        )

        XCTAssertFalse(context.shouldUseGeneratedDetail(resolvedWord: exactMatch))
    }

    func testVocabularyDetailContextTreatsKatakanaAsExactDictionaryReadingMatch() {
        let context = VocabularyDetailContext(
            word: "バカ",
            reading: "",
            meaning: "idiot"
        )
        let exactMatch = makeWord(word: "馬鹿", reading: "ばか")

        XCTAssertFalse(context.shouldUseGeneratedDetail(resolvedWord: exactMatch))
    }

    func testRunPrioritizesCanonicalVerbNearTop() throws {
        let database = try makeDatabase()
        let results = database.search("run")
        let indexByWord = firstIndices(in: results)
        let hashiruIndex = try XCTUnwrap(indexByWord["走る"], "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(hashiruIndex, 3, "Top results: \(topWordSummary(results))")

        for secondaryWord in ["流す", "営む", "構える", "試運転", "助走"] {
            if let secondaryIndex = indexByWord[secondaryWord] {
                XCTAssertGreaterThan(secondaryIndex, hashiruIndex, "Expected 走る ahead of \(secondaryWord). Top results: \(topWordSummary(results))")
            }
        }
    }

    /// Live search uses `.fast`; pressing Return uses `.comprehensive`. Both must agree.
    private func bothModes(_ database: DictionaryDatabase, _ query: String) -> [(mode: String, results: [JishoWord])] {
        [
            ("fast", database.searchResults(query, mode: .fast).allMatches),
            ("comprehensive", database.searchResults(query).allMatches)
        ]
    }

    func testLotteryPrefersTakarakujiFirst() throws {
        let database = try makeDatabase()
        for (mode, results) in bothModes(database, "lottery") {
            let indexByWord = firstIndices(in: results)
            XCTAssertEqual(results.first?.word, "宝くじ", "\(mode): \(topWordSummary(results))")
            for word in ["抽選", "くじ引き", "籤"] {
                XCTAssertLessThan(try XCTUnwrap(indexByWord[word], "\(mode): \(topWordSummary(results))"), 6, "\(mode): \(topWordSummary(results))")
            }
            // 富 means riches first; its lottery sense is secondary.
            if let tomiIndex = indexByWord["富"] {
                XCTAssertGreaterThan(tomiIndex, try XCTUnwrap(indexByWord["籤"]), "\(mode): \(topWordSummary(results))")
            }
        }
    }

    func testRunFindsHashiruFirstInBothModes() throws {
        let database = try makeDatabase()
        for (mode, results) in bothModes(database, "run") {
            let indexByWord = firstIndices(in: results)
            XCTAssertEqual(results.first?.word, "走る", "\(mode): \(topWordSummary(results))")
            // Phrasal "to run out/into/about" come after the plain "to run" verbs.
            for phrasal in ["駆け出す", "駆け込む", "駆け巡る", "走り去る"] {
                if let phrasalIndex = indexByWord[phrasal] {
                    XCTAssertGreaterThan(phrasalIndex, try XCTUnwrap(indexByWord["走る"]), "\(mode): \(topWordSummary(results, limit: 12))")
                }
            }
        }
    }

    func testAnnotatedExactMeaningRanksBeforeLongerPhrases() throws {
        let database = try makeDatabase()
        let results = database.searchResults("lottery").allMatches
        let indexByWord = firstIndices(in: results)
        // "lottery (event)" is the same meaning with a note; "lottery in which participants trace a line" is a phrase.
        let annotatedIndex = try XCTUnwrap(indexByWord["抽選会"], topWordSummary(results, limit: 16))
        if let phraseIndex = indexByWord["阿弥陀籤"] ?? indexByWord["阿弥陀"] {
            XCTAssertLessThan(annotatedIndex, phraseIndex, topWordSummary(results, limit: 16))
        }
    }

    func testCommonEnglishQueriesRankTheCoreWordNearTop() throws {
        let database = try makeDatabase()
        // Any listed word in the top 3 passes. Short romaji-like queries ("go", "so") are
        // left out: exact kana readings (ご, そ) intentionally rank first for those.
        let expectations: [(query: String, words: Set<String>)] = [
            ("eat", ["食べる"]), ("drink", ["飲む"]), ("water", ["水"]), ("book", ["本"]),
            ("dog", ["犬"]), ("cat", ["猫"]), ("come", ["来る"]), ("see", ["見る"]),
            ("write", ["書く"]), ("read", ["読む"]), ("big", ["大きい"]), ("small", ["小さい"]),
            ("house", ["家"]), ("car", ["車"]), ("rain", ["雨"]), ("friend", ["友達"]),
            ("teacher", ["先生"]), ("school", ["学校"]), ("time", ["時間", "時", "時刻"]),
            ("tomorrow", ["明日"]), ("today", ["今日"]), ("hello", ["今日は"]), ("easy", ["簡単"]),
            ("lottery", ["宝くじ"]), ("run", ["走る"]), ("swim", ["泳ぐ"]), ("sleep", ["寝る", "眠る"]),
            ("buy", ["買う"]), ("hot", ["暑い", "熱い"]), ("station", ["駅"])
        ]
        for (query, words) in expectations {
            for (mode, results) in bothModes(database, query) {
                XCTAssertTrue(
                    results.prefix(3).contains { words.contains($0.word) },
                    "\(query) (\(mode)) expected one of \(words.sorted()) in the top 3: \(topWordSummary(results))"
                )
            }
        }
    }

    func testFastAndComprehensiveSearchAgreeOnTopResult() throws {
        let database = try makeDatabase()
        for query in ["lottery", "run", "eat", "water", "hello", "easy", "apple", "go"] {
            let fast = database.searchResults(query, mode: .fast).allMatches
            let full = database.searchResults(query).allMatches
            XCTAssertEqual(fast.first?.word, full.first?.word, "\(query): fast \(topWordSummary(fast, limit: 3)) vs comprehensive \(topWordSummary(full, limit: 3))")
        }
    }

    func testHelloPrefersGreetingEntriesAheadOfSecondaryMeanings() throws {
        let database = try makeDatabase()
        let results = database.search("hello")
        let indexByWord = firstIndices(in: results)
        let greetingWords = ["こんにちは", "もしもし", "どうも", "ハロー", "今日は"]
        let greetingIndices = greetingWords.compactMap { indexByWord[$0] }

        let bestGreetingIndex = try XCTUnwrap(greetingIndices.min(), "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(bestGreetingIndex, 3, "Top results: \(topWordSummary(results))")

        if let maidoIndex = indexByWord["毎度"] {
            XCTAssertLessThan(bestGreetingIndex, maidoIndex, "Expected greeting-first entries to rank above 毎度. Top results: \(topWordSummary(results))")
        }
    }

    func testEasyPrefersLearnerCoreWordsAheadOfFormalGlossMatches() throws {
        let database = try makeDatabase()
        let results = database.search("easy")
        let indexByWord = firstIndices(in: results)

        let kantanIndex = try XCTUnwrap(indexByWord["簡単"], "Top results: \(topWordSummary(results))")
        XCTAssertEqual(kantanIndex, 0, "Top results: \(topWordSummary(results))")

        for lessCentralWord in ["易い", "平易", "容易", "安易"] {
            if let lessCentralIndex = indexByWord[lessCentralWord] {
                XCTAssertLessThan(kantanIndex, lessCentralIndex, "Expected 簡単 ahead of \(lessCentralWord). Top results: \(topWordSummary(results))")
            }
        }

        XCTAssertLessThan(try XCTUnwrap(indexByWord["易しい"], "Top results: \(topWordSummary(results))"), 4, "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(try XCTUnwrap(indexByWord["楽"], "Top results: \(topWordSummary(results))"), 5, "Top results: \(topWordSummary(results))")
    }

    func testHashiruReturnsHashiruNearTop() throws {
        let database = try makeDatabase()
        let results = database.search("hashiru")
        let indexByWord = firstIndices(in: results)

        XCTAssertLessThan(try XCTUnwrap(indexByWord["走る"]), 3)
    }

    func testHonPrefersKanjiEntryForRomajiReading() throws {
        let database = try makeDatabase()
        let results = database.search("hon")
        let indexByWord = firstIndices(in: results)

        XCTAssertEqual(results.first?.word, "本", "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(try XCTUnwrap(indexByWord["本"], "Top results: \(topWordSummary(results))"), 2)
    }

    func testSoPrefersExactKanaEntriesBeforeEnglishGlossMatches() throws {
        let database = try makeDatabase()
        let results = database.searchResults("so", mode: .fast).allMatches
        let indexByWord = firstIndices(in: results)
        let dakaraIndex = try XCTUnwrap(indexByWord["だから"], "Top results: \(topWordSummary(results, limit: 12))")

        XCTAssertEqual(results.first?.word, "祖", "Top results: \(topWordSummary(results, limit: 12))")
        XCTAssertLessThan(dakaraIndex, 12, "Expected だから near the top for so. Top results: \(topWordSummary(results, limit: 12))")
        for exactKanaWord in ["粗", "疎", "俎", "素"] {
            XCTAssertLessThan(
                try XCTUnwrap(indexByWord[exactKanaWord], "Top results: \(topWordSummary(results, limit: 12))"),
                dakaraIndex,
                "Expected exact そ entry \(exactKanaWord) before connector gloss match だから. Top results: \(topWordSummary(results, limit: 12))"
            )
        }
    }

    func testThereforeStillFindsConnectorGlosses() throws {
        let database = try makeDatabase()
        let results = database.search("therefore")
        let topWords = Set(results.prefix(10).map(\.word))

        XCTAssertFalse(
            topWords.isDisjoint(with: ["故に", "従って"]),
            "Expected core therefore entries near the top. Top results: \(topWordSummary(results, limit: 12))"
        )
        XCTAssertFalse(
            topWords.isDisjoint(with: ["其れで", "だから", "其処で", "ですから"]),
            "Expected so/therefore connector entries near the top. Top results: \(topWordSummary(results, limit: 12))"
        )
    }

    func testJapaneseExactMatchStaysFirst() throws {
        let database = try makeDatabase()
        let results = database.search("走る")

        XCTAssertEqual(results.first?.word, "走る")
        XCTAssertEqual(database.search("旦那さん").first?.word, "旦那")
        XCTAssertEqual(database.search(" 旦那 さん ").first?.word, "旦那")
        XCTAssertEqual(database.search("旦那さん、").first?.word, "旦那")
        XCTAssertEqual(database.search("パチモン").first?.word, "パチ物")
        XCTAssertEqual(database.search("パチもん").first?.word, "パチ物")

        let katakanaDameResults = database.searchResults("ダメ")
        let katakanaDameMatch = try XCTUnwrap(katakanaDameResults.primaryMatches.first)
        XCTAssertEqual(katakanaDameMatch.word.word, "駄目")
        XCTAssertEqual(katakanaDameMatch.displayWord, "ダメ")
        XCTAssertEqual(katakanaDameMatch.displayReading, "駄目")

        let hiraganaDameMatch = try XCTUnwrap(database.searchResults("だめ").primaryMatches.first)
        XCTAssertEqual(hiraganaDameMatch.word.word, "駄目")
        XCTAssertEqual(hiraganaDameMatch.displayWord, "だめ")
        XCTAssertEqual(hiraganaDameMatch.displayReading, "駄目")

        let hiraganaTVMatch = try XCTUnwrap(database.searchResults("てれび").primaryMatches.first)
        XCTAssertEqual(hiraganaTVMatch.word.word, "テレビ")
        XCTAssertEqual(hiraganaTVMatch.displayWord, "てれび")
        XCTAssertEqual(hiraganaTVMatch.displayReading, "テレビ")

        XCTAssertEqual(try XCTUnwrap(database.resolve("旦那さん")).word, "旦那")
        XCTAssertEqual(try XCTUnwrap(database.resolve("旦那さん\u{200B}")).word, "旦那")
        XCTAssertEqual(try XCTUnwrap(database.resolve("御父さん")).word, "お父さん")
        XCTAssertEqual(try XCTUnwrap(database.resolve("パチモン")).word, "パチ物")
        XCTAssertEqual(try XCTUnwrap(database.resolve("パチもん")).word, "パチ物")
        XCTAssertEqual(try XCTUnwrap(database.resolveVocabulary(word: "もの", reading: "もの", meaning: "thing; stuff")).word, "物")
        XCTAssertEqual(try XCTUnwrap(database.resolveVocabulary(word: "もの", reading: "もの", meaning: "person")).word, "者")
        XCTAssertEqual(try XCTUnwrap(database.resolveVocabulary(word: "空く", reading: "aku", meaning: "to become empty")).reading, "あく")
        XCTAssertEqual(try XCTUnwrap(database.resolveVocabulary(word: "空く", reading: "suku", meaning: "to become empty")).reading, "すく")
        XCTAssertNotNil(database.resolve("食べました"))
        XCTAssertNotNil(database.resolve("高かった"))
        XCTAssertNotNil(database.resolve("行った"))
    }

    func testJapaneseSearchSeparatesPartialMatchesIntoDedicatedSection() throws {
        let database = try makeDatabase()
        let results = database.searchResults("辞書")

        XCTAssertEqual(results.primaryMatches.first?.word.word, "辞書")
        XCTAssertTrue(results.primaryMatches.contains { $0.word.word == "辞書アプリ" })
        XCTAssertTrue(results.primaryMatches.contains { $0.word.word == "辞書を引く" })
        XCTAssertFalse(results.primaryMatches.contains { $0.displayWord == "辞" || $0.displayWord == "書" })

        let partialWords = Set(results.partialMatches.map(\.displayWord))
        XCTAssertEqual(partialWords, Set(["辞", "書"]), "Partial matches: \(results.partialMatches.map(\.displayWord))")
        XCTAssertTrue(results.partialMatches.contains { $0.displayWord == "辞" && $0.displayReading == "ことば" })
        XCTAssertTrue(results.partialMatches.contains { $0.displayWord == "書" && $0.displayReading == "ふみ" })
    }

    func testHonorificQueryUsesPartialMatchesInsteadOfDerivedPrimaryMatches() throws {
        let database = try makeDatabase()
        let results = database.searchResults("旦那さん")

        XCTAssertTrue(results.primaryMatches.isEmpty, "Primary matches: \(results.primaryMatches.map(\.displayWord))")

        let partialDisplayWords = results.partialMatches.map(\.displayWord)
        XCTAssertTrue(partialDisplayWords.contains("旦那"), "Partial matches: \(partialDisplayWords)")
        XCTAssertTrue(partialDisplayWords.contains("さん"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("旦那芸"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("旦那衆"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("3"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("三"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("讃"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("賛"), "Partial matches: \(partialDisplayWords)")
        XCTAssertFalse(partialDisplayWords.contains("酸"), "Partial matches: \(partialDisplayWords)")
    }

    func testSuruCompoundPrefersStemEntryOverGenericSuru() throws {
        let database = try makeDatabase()
        let results = database.search("夜勤する")
        let indexByWord = firstIndices(in: results)

        let nightShiftIndex = try XCTUnwrap(indexByWord["夜勤"], "Top results: \(topWordSummary(results))")
        XCTAssertLessThan(nightShiftIndex, 2, "Top results: \(topWordSummary(results))")

        if let suruIndex = indexByWord["為る"] {
            XCTAssertLessThan(nightShiftIndex, suruIndex, "Expected 夜勤 before 為る. Top results: \(topWordSummary(results))")
        }
    }

    func testSuruVerbalNounConjugationUsesStem() throws {
        let table = try XCTUnwrap(
            ConjugationEngine.conjugate(
                word: "了解",
                reading: "りょうかい",
                partsOfSpeech: ["suru verb"]
            )
        )

        let positive = try XCTUnwrap(table.sections.first { $0.title == "Positive" })
        let negative = try XCTUnwrap(table.sections.first { $0.title == "Negative" })
        let masu = try XCTUnwrap(table.sections.first { $0.title == "Masu" })

        XCTAssertEqual(positive.forms.first { $0.label == "Present:" }?.value, "了解する")
        XCTAssertEqual(positive.forms.first { $0.label == "Past:" }?.value, "了解した")
        XCTAssertEqual(negative.forms.first { $0.label == "Present:" }?.value, "了解しない")
        XCTAssertEqual(masu.forms.first { $0.label == "Present:" }?.value, "了解します")
    }

    func testKeiyodoshiConjugatesAsNaAdjective() throws {
        let table = try XCTUnwrap(
            ConjugationEngine.conjugate(
                word: "変",
                reading: "へん",
                partsOfSpeech: ["adjectival nouns or quasi-adjectives (keiyodoshi)"]
            )
        )

        let positive = try XCTUnwrap(table.sections.first { $0.title == "Positive" })
        let negative = try XCTUnwrap(table.sections.first { $0.title == "Negative" })

        XCTAssertEqual(positive.forms.first { $0.label == "Present:" }?.value, "変な")
        XCTAssertEqual(positive.forms.first { $0.label == "Present:" }?.alternateValue, "変だ")
        XCTAssertEqual(positive.forms.first { $0.label == "-eba conditional:" }?.value, "変であれば")
        XCTAssertEqual(positive.forms.first { $0.label == "Presumptive:" }?.value, "変だろう")

        XCTAssertEqual(negative.forms.first { $0.label == "Present:" }?.value, "変ではない")
        XCTAssertEqual(negative.forms.first { $0.label == "Present:" }?.alternateValue, "変じゃない")
        XCTAssertEqual(negative.forms.first { $0.label == "-te:" }?.value, "変ではなくて")
        XCTAssertEqual(negative.forms.first { $0.label == "-tara conditional:" }?.value, "変ではなかったら")
    }

    func testHomeRunStillFindsBaseballEntries() throws {
        let database = try makeDatabase()
        let results = database.search("home run")
        let topWords = Set(results.prefix(10).map(\.word))

        XCTAssertFalse(topWords.isDisjoint(with: ["ホームラン", "サヨナラホームラン", "本塁打王"]))
    }

    func testMultiwordEnglishQueryFallsBackToTokenPartialMatches() throws {
        let database = try makeDatabase()
        let results = database.searchResults("soy protein")
        let partialWords = Set(results.partialMatches.map(\.word.word))

        XCTAssertTrue(results.primaryMatches.isEmpty, "Primary matches: \(topWordSummary(results.primaryMatches.map(\.word)))")
        XCTAssertLessThanOrEqual(results.partialMatches.count, 2, "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.isDisjoint(with: ["大豆", "豆"]), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.isDisjoint(with: ["タンパク質", "プロテイン", "蛋白"]), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
    }

    func testMultiwordEnglishTokenFallbackDoesNotUseRomajiMatches() throws {
        let database = try makeDatabase()
        let results = database.searchResults("claw machine")
        let partialWords = Set(results.partialMatches.map(\.word.word))

        XCTAssertTrue(results.primaryMatches.isEmpty, "Primary matches: \(topWordSummary(results.primaryMatches.map(\.word)))")
        XCTAssertLessThanOrEqual(results.partialMatches.count, 2, "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.contains("マチネ"), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.isDisjoint(with: ["機", "機械", "マシン"]), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
    }

    func testMultiwordEnglishPrimaryMatchSuppressesNoisyPartials() throws {
        let database = try makeDatabase()
        let results = database.searchResults("Gen Z")
        let primaryWords = Set(results.primaryMatches.map(\.word.word))
        let partialWords = Set(results.partialMatches.map(\.word.word))

        XCTAssertTrue(primaryWords.contains("Ｚ世代"), "Primary matches: \(topWordSummary(results.primaryMatches.map(\.word)))")
        XCTAssertFalse(partialWords.contains("そよ風"), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.contains("星味泥"), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertFalse(partialWords.contains("ゼブラソマ属"), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
        XCTAssertTrue(partialWords.isEmpty || partialWords == Set(["Ｚ"]), "Partial matches: \(topWordSummary(results.partialMatches.map(\.word)))")
    }

    func testShortNaAdjectiveFallsBackToSentenceTextExamples() throws {
        let database = try makeDatabase()
        let word = try XCTUnwrap(database.resolve("変"))
        let sentences = database.exampleSentences(for: word)

        XCTAssertFalse(sentences.isEmpty)
        XCTAssertTrue(sentences.contains { $0.japanese.contains("変") })
    }

    func testOneCharacterKanjiWordHasExampleSentences() throws {
        let database = try makeDatabase()
        let word = try XCTUnwrap(database.resolve("猫"))
        let sentences = database.exampleSentences(for: word, preferredForm: "猫")

        XCTAssertFalse(sentences.isEmpty)
        XCTAssertTrue(sentences.allSatisfy { $0.japanese.contains("猫") })
    }

    func testFlashcardExampleUsesTheWordsMainMeaning() throws {
        let database = try makeDatabase()
        // Flashcards ask for one example; it must say "cat", not an idiom like 猫に小判.
        let sentence = try XCTUnwrap(database.exampleSentences(for: "猫", limit: 1).first)

        XCTAssertTrue(sentence.english.lowercased().contains("cat"), "\(sentence.japanese) | \(sentence.english)")
        XCTAssertGreaterThanOrEqual(sentence.japanese.count, 5, "Too short to show usage: \(sentence.japanese)")
    }

    func testExampleSentencesAreCachedForDetailWarmup() throws {
        let database = try makeDatabase()
        let word = try XCTUnwrap(database.resolve("内臓"))

        XCTAssertNil(database.cachedExampleSentences(for: word, preferredForm: "内臓"))
        let sentences = database.exampleSentences(for: word, preferredForm: "内臓")
        let cached = try XCTUnwrap(database.cachedExampleSentences(for: word, preferredForm: "内臓"))

        XCTAssertFalse(sentences.isEmpty)
        XCTAssertEqual(cached.map(\.japanese), sentences.map(\.japanese))
    }

    func testKanjiDetailsLoadForNaizou() throws {
        let database = try makeDatabase()
        let kanji = database.kanjiDetails(for: "内臓")

        XCTAssertEqual(kanji.map(\.kanji), ["内", "臓"])
        let first = try XCTUnwrap(kanji.first)
        let second = try XCTUnwrap(kanji.dropFirst().first)
        XCTAssertTrue(first.meanings.contains("inside"))
        XCTAssertTrue(second.meanings.contains("viscera"))
    }

    func testSentenceFuriganaKeepsIchidoAsSingleReading() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "一度手を止めて",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "一度" && $0.reading == "いちど" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "手" && $0.reading == "て" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "一" && $0.reading == "ひと" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaMergesAdjacentKanjiCompounds() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "一次面接を受けた会社は何社ありますか。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "一次" && $0.reading == "いちじ" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "面接" && $0.reading == "めんせつ" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "何社" && $0.reading == "なんしゃ" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "一" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaCorrectsDeviceKunReadingBeforeCompoundMerge() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.mergeCompoundReadingsForTesting(in: [
            ExampleSentence.FuriganaToken(surface: "一", reading: "ひと"),
            ExampleSentence.FuriganaToken(surface: "次", reading: "じ")
        ], compoundReadingProvider: database.furiganaReading)

        XCTAssertEqual(tokens.first?.surface, "一次")
        XCTAssertEqual(tokens.first?.reading, "いちじ")
    }

    func testSentenceFuriganaSplitsVisibleOkuriganaFromReading() {
        let tokens = SentenceFuriganaTokenizer.tokens(in: "どこまで話したっけ？")

        XCTAssertTrue(
            tokens.contains { $0.surface == "話" && $0.reading == "はな" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "し" && $0.reading == nil },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "話し" && $0.reading == "はなし" },
            "Tokens: \(tokens)"
        )
    }

    func testPrecomputedSentenceFuriganaKeepsRubyOverKanjiWhenParticleUsesSpokenReading() throws {
        let tokens = try XCTUnwrap(
            SentenceFuriganaTokenizer.precomputedTokens(from: [
                ExampleSentence.FuriganaToken(
                    surface: "何を考えてるの",
                    reading: "なにおかんがえてるの"
                ),
                ExampleSentence.FuriganaToken(surface: "？", reading: nil),
            ])
        )

        XCTAssertEqual(
            tokens,
            [
                ExampleSentence.FuriganaToken(surface: "何", reading: "なに"),
                ExampleSentence.FuriganaToken(surface: "を", reading: nil),
                ExampleSentence.FuriganaToken(surface: "考", reading: "かんが"),
                ExampleSentence.FuriganaToken(surface: "えてるの", reading: nil),
                ExampleSentence.FuriganaToken(surface: "？", reading: nil),
            ]
        )
    }

    func testFuriganaRendererKeepsTrailingPunctuationWithPreviousToken() {
        let groups = FuriganaSentenceText.nonBreakingTokenGroups(from: [
            ExampleSentence.FuriganaToken(surface: "考", reading: "かんが"),
            ExampleSentence.FuriganaToken(surface: "えるしかないね", reading: nil),
            ExampleSentence.FuriganaToken(surface: "。", reading: nil)
        ])

        XCTAssertEqual(groups.map { $0.map(\.surface).joined() }, ["考", "えるしかないね。"])
        XCTAssertEqual(groups.first?.first?.reading, "かんが")
    }

    func testFuriganaRendererDoesNotAttachReadableKanjiToPreviousToken() {
        let groups = FuriganaSentenceText.nonBreakingTokenGroups(from: [
            ExampleSentence.FuriganaToken(surface: "次", reading: "つぎ"),
            ExampleSentence.FuriganaToken(surface: "考", reading: "かんが")
        ])

        XCTAssertEqual(groups.map { $0.map(\.surface).joined() }, ["次", "考"])
    }

    func testSentenceFuriganaTokenizerKeepsYarikataAndKangaeSeparate() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "だよね、たぶん最初から別のやり方考えた",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "方" && $0.reading?.isEmpty == false },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "考" && $0.reading == "かんが" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "方考" },
            "Tokens: \(tokens)"
        )
    }

    func testSearchHistoryReaddingQueryMovesItToTopCaseInsensitive() {
        let store = SearchHistoryStore.shared
        store.clear()
        defer { store.clear() }

        store.add("apple")
        store.add("banana")
        store.add("APPLE")

        XCTAssertEqual(store.entries.map(\.query), ["APPLE", "banana"])
    }

    func testSearchHistoryReaddingQueryRefreshesTimestamp() throws {
        let store = SearchHistoryStore.shared
        store.clear()
        defer { store.clear() }

        store.add("cat")
        let originalDate = try XCTUnwrap(store.entries.first?.date)

        Thread.sleep(forTimeInterval: 0.02)
        store.add("cat")
        let refreshedDate = try XCTUnwrap(store.entries.first?.date)
        XCTAssertGreaterThan(refreshedDate, originalDate)
    }

    func testSearchHistoryMaintainsMaxEntriesAfterReadd() {
        let store = SearchHistoryStore.shared
        store.clear()
        defer { store.clear() }

        for index in 0..<100 {
            store.add("q\(index)")
        }
        store.add("q0")

        XCTAssertEqual(store.entries.count, 100)
        XCTAssertEqual(store.entries.first?.query, "q0")
        XCTAssertEqual(store.entries.last?.query, "q1")
    }

    func testSearchHistoryRemoveDeletesOnlyTargetEntry() throws {
        let store = SearchHistoryStore.shared
        store.clear()
        defer { store.clear() }

        store.add("apple")
        store.add("banana")
        store.add("carrot")

        let bananaEntry = try XCTUnwrap(store.entries.first { $0.query == "banana" })
        store.remove(bananaEntry)

        XCTAssertEqual(store.entries.map(\.query), ["carrot", "apple"])
    }

    func testSearchHistoryRemovePersistsToUserDefaults() throws {
        let store = SearchHistoryStore.shared
        store.clear()
        defer { store.clear() }

        store.add("alpha")
        store.add("beta")

        let alphaEntry = try XCTUnwrap(store.entries.first { $0.query == "alpha" })
        store.remove(alphaEntry)

        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: "searchHistoryV1"))
        let persisted = try JSONDecoder().decode([SearchHistoryEntry].self, from: data)

        XCTAssertEqual(persisted.map(\.query), ["beta"])
    }

    func testSentenceFuriganaTokenizerAddsReadingsForKanjiTokens() {
        let tokens = SentenceFuriganaTokenizer.tokens(in: "私は眠らなければなりません。")

        XCTAssertFalse(tokens.isEmpty)
        XCTAssertTrue(tokens.contains { $0.surface == "私" && ($0.reading?.isEmpty == false) })
        XCTAssertTrue(tokens.contains { $0.surface.contains("眠") && ($0.reading?.isEmpty == false) })
    }

    func testImportedFlashcardExampleGeneratesFuriganaTokens() {
        let sentence = ExampleSentence(
            japanese: "日本語を学びます。",
            english: "I study Japanese.",
            generatingFuriganaWith: { surface in
                surface == "日本語" ? "にほんご" : nil
            }
        )

        XCTAssertEqual(sentence.japanese, "日本語を学びます。")
        XCTAssertEqual(sentence.english, "I study Japanese.")
        XCTAssertTrue(
            sentence.furiganaTokens.contains {
                $0.surface == "日本語" && $0.reading == "にほんご"
            },
            "Tokens: \(sentence.furiganaTokens)"
        )
    }

    func testSentenceFuriganaTokenizerPrefersVocabularyReadings() {
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "何？",
            preferredReadings: ["何": "なに"]
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "何" && $0.reading == "なに" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerAppliesVocabularyReadingAcrossKanaPrefix() {
        // Apple's tokenizer splits この前 into この + 前 and mis-reads 前 as ぜん.
        // The vocabulary reading (このまえ) must reach the split kanji so 前 shows まえ.
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "この前、それ飲むって言ってたよね。",
            preferredReadings: ["この前": "このまえ"]
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "前" && $0.reading == "まえ" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "前" && $0.reading == "ぜん" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerAppliesVocabularyReadingToInflectedAdjectiveStem() throws {
        let tokens = try XCTUnwrap(SentenceFuriganaTokenizer.precomputedTokens(
            from: [
                .init(surface: "こだわり", reading: nil),
                .init(surface: "強", reading: "きょう"),
                .init(surface: "すぎじゃん", reading: nil),
                .init(surface: "。", reading: nil),
            ],
            preferredReadings: ["強い": "つよい"]
        ))

        XCTAssertTrue(
            tokens.contains { $0.surface == "強" && $0.reading == "つよ" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "強" && $0.reading == "きょう" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerNormalizesRomajiPreferredReadings() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "あいつら、めっちゃ差別主義だよ。",
            preferredReadings: ["差別主義": "sabetsu shugi"],
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "差別主義" && $0.reading == "さべつしゅぎ" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.reading?.localizedCaseInsensitiveContains("sabetsu") == true },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerReadsNaniBeforeObjectParticle() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "一体何を信じるのだ？",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "何" && $0.reading == "なに" },
            "Tokens: \(tokens)"
        )
    }

    func testPrecomputedSentenceFuriganaCorrectsNaniBeforeMiru() throws {
        let tokens = try XCTUnwrap(
            SentenceFuriganaTokenizer.precomputedTokens(from: [
                ExampleSentence.FuriganaToken(surface: "何", reading: "なん"),
                ExampleSentence.FuriganaToken(surface: "見", reading: "み"),
                ExampleSentence.FuriganaToken(surface: "てんだよ", reading: nil),
            ])
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "何" && $0.reading == "なに" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "何" && $0.reading == "なん" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerUsesDictionaryReadingForAmbiguousKanji() throws {
        let database = try makeDatabase()

        XCTAssertEqual(database.furiganaReading(for: "他"), "ほか")

        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "他も見てから決めたほうがいいよ。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "他" && $0.reading == "ほか" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "も" && $0.reading == nil },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "他" && $0.reading == "た" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerKeepsIAdjectiveStemReadingBeforeKanaSuffix() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "ほんとそれ、今日マジで暑すぎる。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "今日" && $0.reading == "きょう" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "暑" && $0.reading == "あつ" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "暑" && $0.reading == "しょ" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerDoesNotMergeVerbStemWithPreviousKanji() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "だよね、外出た瞬間もうムワッとしてやばかった。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "外" && $0.reading == "そと" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "出" && $0.reading == "で" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "外出" && $0.reading == "がいしゅつ" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "瞬間" && $0.reading == "しゅんかん" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerKeepsRealCompoundBeforeSuru() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "だよね、外出した瞬間もうムワッとしてやばかった。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "外出" && $0.reading == "がいしゅつ" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "瞬間" && $0.reading == "しゅんかん" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerKeepsContextualSingleKanjiReading() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "外は暑すぎる。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "外" && $0.reading == "そと" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "外" && $0.reading == "ほか" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaTokenizerKeepsNenNoTameReadingInConversationReply() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "たぶんそのままで大丈夫だと思うけど、念のためパッケージ見てみて。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "思" && $0.reading == "おも" },
            "Tokens: \(tokens)"
        )
        XCTAssertTrue(
            tokens.contains { $0.surface == "念" && $0.reading == "ねん" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "念" && $0.reading == "おも" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaReadsNanikaAsNani() throws {
        let database = try makeDatabase()
        let tokens = SentenceFuriganaTokenizer.tokens(
            in: "また何かあったら言ってね。",
            compoundReadingProvider: database.furiganaReading
        )

        XCTAssertTrue(
            tokens.contains { $0.surface == "何" && $0.reading == "なに" },
            "Tokens: \(tokens)"
        )
        XCTAssertFalse(
            tokens.contains { $0.surface == "何" && $0.reading == "なん" },
            "Tokens: \(tokens)"
        )
    }

    func testSentenceFuriganaReadsNaniBeforeSafeParticles() throws {
        let database = try makeDatabase()

        for sentence in ["何に使うの？", "何より大事だ。"] {
            let tokens = SentenceFuriganaTokenizer.tokens(
                in: sentence,
                compoundReadingProvider: database.furiganaReading
            )
            XCTAssertTrue(
                tokens.contains { $0.surface == "何" && $0.reading == "なに" },
                "\(sentence) → \(tokens)"
            )
            XCTAssertFalse(
                tokens.contains { $0.surface == "何" && $0.reading == "なん" },
                "\(sentence) → \(tokens)"
            )
        }
    }

    func testSentenceFuriganaReadsKuruWithFormDependentReading() throws {
        let database = try makeDatabase()

        func reading(of kanji: String, in sentence: String) -> String? {
            SentenceFuriganaTokenizer
                .tokens(in: sentence, compoundReadingProvider: database.furiganaReading)
                .first { $0.surface == kanji }?
                .reading
        }

        // き forms: て/た/ます/なさい/ながら use the masu-stem.
        for sentence in ["気ある感じで来てる。", "昨日来た。", "明日来ます。", "早く来なさい。", "歌い来ながら歩く。"] {
            XCTAssertEqual(reading(of: "来", in: sentence), "き", sentence)
        }

        // こ forms: negatives and られる/させる use the こ stem.
        for sentence in ["まだ来ない。", "来られると困る。"] {
            XCTAssertEqual(reading(of: "来", in: sentence), "こ", sentence)
        }

        // 来年 is らいねん, not the verb — the resolver must not fire on it.
        XCTAssertNotEqual(
            reading(of: "来", in: "来年来る。"), "き",
            "来 in 来年 should not be read as the verb stem"
        )
    }

    func testPrecomputedFuriganaDecodesAndPeelsOkurigana() throws {
        // Shape stored in sentences.furigana by the offline analyzer: per-morpheme
        // surface + hiragana reading (null for pure kana). Okurigana must be peeled
        // so ruby sits only on the kanji.
        let json = #"[{"s":"来","r":"き"},{"s":"てる","r":null},{"s":"食べ","r":"たべ"},{"s":"た","r":null}]"#
        let tokens = try XCTUnwrap(SentenceFuriganaTokenizer.precomputedTokens(fromJSON: json))

        XCTAssertEqual(tokens, [
            .init(surface: "来", reading: "き"),
            .init(surface: "てる", reading: nil),
            .init(surface: "食", reading: "た"),
            .init(surface: "べ", reading: nil),
            .init(surface: "た", reading: nil),
        ], "Tokens: \(tokens)")

        XCTAssertNil(SentenceFuriganaTokenizer.precomputedTokens(fromJSON: "not json"))
        XCTAssertNil(SentenceFuriganaTokenizer.precomputedTokens(fromJSON: "[]"))
    }
}
