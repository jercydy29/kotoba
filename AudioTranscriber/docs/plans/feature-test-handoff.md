# Kotoba feature test handoff (October 22, 2026)

The owner asked for every untested feature of Kotoba to be tested on the real iPhone before App Store submission. Use the `/iphone-use` skill to drive the phone (iPhone 16, iOS 27, udid 00008140-001115240C40801C). The owner has ADHD mode on: lead with the next action, number steps, restate progress each turn.

## Phone state now

- Kotoba on the phone is a **Debug build of 1.0 (4) plus the rating prompt**, installed with `devicectl` over TestFlight build 1.0 (4) on October 23, 2026; app data was kept. Reinstall from TestFlight to get the Release build back.
- Purchases: signed out of Media & Purchases; signed in to the sandbox tester Kotoba Tester1 (`kimhenge754+kotoba1@gmail.com`, region Japan). The sandbox Pro subscription had lapsed again on October 23 at 10:20 ("5 free translations left today"); it came back on its own once that morning. Prices show in yen.
- Refined English is off on the phone: its saved setting was cleared on October 23 to test the new default.
- When the phone runner is released after idling, `phone_reconnect` once; the owner may need to unlock the phone.

## Already tested (don't repeat)

Typing and voice translation, Listen, free counter and the limit opening the paywall, Save to favorites (one sentence), Casual tone, Suggest reply, history list, dictionary romaji search and the word page, the paywall and its legal links, starting the trial, Pro unlocking, onboarding (seen by the owner), Privacy Policy link, Manage subscription.

## Session 2 results (October 22, 2026, evening)

- **Restore Purchases:** with no active subscription it shows "No purchase found / No active subscription found" (correct). Restore can't be tested while subscribed: the paywall only opens for free users.
- **Sandbox:** each trial lasts about 8 minutes, then Apple's sandbox renewal fails ("Your payment method was declined") and Pro turns off. To get Pro back: paywall › Manage subscription › Reset Eligibility › Confirm, then Continue with Monthly (the sheet shows the trial even though the paywall button doesn't say "Start free trial"). The owner confirms the sheet. Free translations are 0 for October 22.
- **Favorites ✅:** Words empty state; create, rename (swipe), delete (long-press) deck; built-in Saved Words has no swipe actions; add card, Save and add another, duplicate warning, edit card, delete card; study: reveal, Knew it / Didn't know, Previous card (clears that card's grade), shuffle, Deck complete %, Review the N you missed, Study again.
- **Translate ✅:** all 9 tones, custom context (re-translates on Set), Copy Japanese, Copy Refined English, save key-vocabulary word, Cancel (field ✕ while translating keeps the text), 500-character cap, tapping a Recent phrase. Try again skipped (needs Airplane Mode, which also cuts the Wi-Fi link to the phone). Quality note: Osaka-ben gave 今日は手伝ってくれてありがとう。 for "Thank you for your help today." (no Kansai features).
- **History ✅:** English and Japanese search, no-matches state, swipe delete, reopening an old item restores its text, tone, and translation. Clear All History not run (erases real history).
- **Dictionary ✅:** Japanese, English, and romaji search; search history; word page (Listen starts, Save word, Other forms, related words, examples on 学校); kanji page with stroke order; Back and swipe back; "tako" easter egg; handwriting (十 recognized, picking a candidate replaces the search).
- **Bug found (dictionary examples):** one-character words (猫, 犬, 駅, 水, 車, 人, 本…) never show examples. `scripts/build_dictionary_db.py:629-631` links only words of 2+ characters, and the app fallback also skips them (`DictionaryDatabase.swift:3651`). The bundled DB has 736 sentences containing 猫 but 0 linked.
- **Bug found (handwriting first use):** "Downloading Japanese handwriting model..." is the result of the last recognition (`DictionaryView.swift:2071-2076`), and `finishModelDownload` (`:2123`) never re-runs it, so the message stayed 80+ seconds until the next stroke recognized at once.
- **Design question:** opening a related word replaces the word page, so Back from 猫車 goes to the results, not to 猫.
- **Settings ✅:** Light/Dark/System, Show corrected English, Show furigana, Translate button Icon only/Text label, How to read (Front/Back), Part of speech, Example sentence, Example translation (disabled while Example sentence is off), Contact us (Gmail draft to ekimheng.apps@gmail.com, closed unsent; `mailto:` has no subject by design), Rate (App Store says "App Not Available", expected before release), Terms (Apple EULA), Credits, Withdraw agreement then Cancel and Continue on the "Turn translation back on?" sheet. Every setting was put back.
- **Privacy link:** the in-app Privacy Policy opens `transcriber-gamma.vercel.app/privacy` (`StoreKitManager.swift:217`); App Store Connect lists `https://kotobajapanese.com/privacy`.
- **Import ✅:** `.apkg` (old `collection.anki2` layout; HTML cleaned), CSV with header (quoted comma kept, all 5 columns matched), manual column change, new deck, existing deck ("Added 1, skipped 2"), Anki text export with `#` headers, Paste from Clipboard (Quizlet tab list). Test files: scratchpad `kotoba-import-test`; copies remain in the phone's Files › Downloads. Test decks, saved words, and history entries from this session were deleted afterwards.
- **Bug found (import, data loss):** "Update existing cards" replaces the whole card (`FavoritesStore.swift:468-477`), so a column missing from the file wipes that field: 犬's example and translation were erased by a file without those columns. The result also counted 2 unchanged cards as "updated 3".
- **Bug found (paste):** a line break in the phrase field submits (`ContentView.swift:862-865`), so pasting multi-line text joins the lines with no space ("student先生") and starts a translation, which spends a free translation.
- **Not tested:** Try again (skipped), Clear All History (needs the owner's OK), Siri action (optional), Restore while subscribed (paywall unreachable for Pro).
- **Reply coach ✅:** Suggest another, Copy suggested reply, practice sheet (Generate Them/Me, Conversation finished, Start over, Clear).
- **Bug found:** Add Card's Example and Translation fields grow to several lines (`axis: .vertical`, `FavoritesView.swift:1209`), so Return adds a line break and `.onSubmit` never runs, though the key reads "next"/"done" (`:1216`). Not fixed yet.
- **Design question for the owner:** a card's answer shows the dictionary's first meaning instead of the meaning typed when the word is in the dictionary (`FavoritesView.swift:1722`).

## Session 3: bug fixes (October 22, 2026, night)

Not committed; the build number is still 2. These fixes mean the next upload is build 3. Debug build installed on the iPhone 16 with `devicectl` (no uninstall). Device checks ran on the sandbox Pro plan, which was active at the time.

1. **Import update (data loss): fixed in code.** `FavoritesStore.importCards` now merges: a field the row doesn't supply (unmapped column or empty cell) keeps its value, and a row that changes nothing counts as skipped. The Duplicates footer now says empty fields stay as they are. Tests: `testImportUpdateKeepsFieldsTheFileDoesNotSupply` (the device repro: "added 0, updated 1, skipped 2", example kept), `testImportUpdateReplacesExamplesTheFileSupplies`. **Device ✅:** imported `Kotoba CSV Test.csv` into a new deck ("Added 3."), then `Kotoba CSV Update.csv` into it with Update on: "Added 1, updated 1, skipped 1." Edit Card for 犬 showed meaning "doggy (updated)" with 犬が好きです。 / I like dogs. kept. The new footer text showed.
2. **Multi-line paste: fixed in code.** New `KotobaLineBreakEdit` and `.kotobaReturnKey` (`AppTheme.swift`, Fields) compare the text before and after each edit. One inserted line break (plus any autocorrection accepted by the same key) is Return: it's removed and the phrase translates. Line breaks that come with other text (a paste or dictation) become single spaces and nothing is submitted. Known limit: an autocorrection that only appends letters ("goin" → "going") on Return counts as a paste, so Return must be pressed again. Tests: `KotobaLineBreakEditTests` (7). **Device ✅:** typing "Kotoba return test" and pressing Return translated it (Refined English had no line break). Pasting the phone's clipboard (the session 2 Quizlet list, `学生⇥student⏎先生⇥teacher⏎友達⇥friend⏎`) gave `学生⇥student 先生⇥teacher 友達⇥friend ` and nothing was translated after 4.5 s (tabs are kept). The keyboard's "done" key is Return, so tapping it afterwards translated, as designed. Universal Clipboard didn't carry text from the Mac (`pbcopy`), so the phone's own clipboard was used.
3. **Add Card Example fields: fixed in code.** The same `.kotobaReturnKey` on every Add Card field: Return moves to the next field (Translation's "done" closes the keyboard) without leaving a line break; wrapping to 4 lines is unchanged. **Device ✅** (Edit Card for 犬): Return in "Japanese sentence" moved focus to Translation and the sentence stayed 犬が好きです。 (no line break); Return ("done") in Translation closed the keyboard and the text stayed I like dogs. Wrapping and a paste into these fields were not checked on the phone.
4. **Handwriting first use: fixed in code.** `MLKitJapaneseHandwritingRecognizer.recognize` shows "Downloading Japanese handwriting model...", waits for the download, then recognizes the same drawing. If the download fails it shows "Retrying Japanese handwriting download. Check your connection."; the next stroke retries. **Device ✅ (success path):** a temporary DEBUG launch argument deleted the model (`isModelDownloaded` true → false; MLKit refused the delete at app launch with "Deletion failed" and accepted it 3 s later). One stroke showed "Downloading Japanese handwriting model..."; the log showed the download finished 1.7 s later and 一 was recognized with no second stroke. The temporary hook and logs were removed afterwards and the final build reinstalled. **Not checked:** the failure path, because cutting the network also cuts the Wi-Fi link to the phone.
5. **Privacy Policy URL: fixed.** `curl` on October 22: `https://kotobajapanese.com/privacy` and `https://transcriber-gamma.vercel.app/privacy` both return 200 and are byte-identical (10,569 bytes, same MD5). `SubscriptionLinks.privacyPolicy` now opens kotobajapanese.com (used by the paywall, onboarding, and Settings). The other `transcriber-gamma` references are the live API endpoints (`TranslationService`, `SuggestReplyService` ×2, `AppAttestClient`) and stay. No test referenced the URL. **Device ✅:** Settings › Privacy Policy opened Safari at `kotobajapanese.com` with "Kotoba Privacy Policy". That Safari tab is still open.

Unit tests on the iPhone 16 (workspace, skipping `PaywallStoreKitTests` and the five `testSearchHistory…` tests): 163 ran, 157 passed. The 6 failures (12 assertions) are the six known `DictionaryDatabaseSearchTests` failures (APP_READINESS_TODO "Known test failures"). All 11 new tests passed. After removing the temporary code: `FlashcardDeckStoreTests`, `KotobaLineBreakEditTests`, `FlashcardImportFormatTests`, `FlashcardCSVParserTests`: 36 of 36 passed.

Cleanup on the phone: the test deck "Kotoba CSV Test" and the two test translations (History and Recent) were deleted; dictionary search history and input mode were unchanged; the Mac clipboard text was restored. The handwriting model was re-downloaded by the test. Settings were not changed.

Follow-ups the owner asked for the same night:

6. **Custom context paste: fixed.** The custom context field uses the same `.kotobaReturnKey`: pasted lines become spaces and wait for Set or Return; Return applies the context. **Device ✅:** typing "talking to my boss" and pressing Return applied it (chip "Casual + talking to my boss", keyboard closed, no line break); then cleared back to Casual. A multi-line paste into this field wasn't repeated on the phone: the phone's clipboard by then held the owner's own text, which wasn't overwritten. The same code passed the multi-line paste check in the phrase field.
7. **Return over selected text: fixed.** A lone Return that replaced selected text now leaves the text as it was (before, the selection was deleted). Trade-off: an autocorrection that only deletes letters, accepted by Return, is undone. Test: `testReturnOverSelectedTextKeepsTheSelection`. **Device ✅:** in the phrase field, "I like cats" with "cats" selected, Return translated "I like cats" (猫が好き。). The history entry was deleted afterwards.

`KotobaLineBreakEditTests` (8) and `FlashcardDeckStoreTests` on the iPhone: 16 of 16 passed. Final Debug build reinstalled with `devicectl`. Full suite on the final code (same skips as above): 164 ran, 158 passed; the 6 failures are the same known `DictionaryDatabaseSearchTests`.

Not tested: the handwriting download-failure message; a multi-line paste into Custom context and the Add Card fields; Return that also accepts an autocorrection (the code assumes iOS can apply both in one update); Return after confirming Japanese IME input; the iOS 16 code path of `.kotobaReturnKey` (the phone runs iOS 27; iOS 16 uses the `onChange` capture of the old value); a Release build; Return on the free plan with no translations left (it should open the paywall).

Out of scope (owner's call): one-character words never show examples; needs a dictionary rebuild.

## Translation speed (October 22, 2026, night)

Measured from Vercel's `api_timing` logs (the hobby plan keeps them under an hour) on two real translations from the iPhone 16, warm server:

| Step | Short phrase | Full sentence |
|---|---|---|
| App Attest + rate limit | 54 ms | 33 ms |
| Apple subscription lookup (not timed; the unexplained gap) | ~350 ms | ~0 ms (cached) |
| DeepSeek stream opens / first token / full answer | 356 / 998 / 1,325 ms | 371 / 749 / 1,260 ms |
| Vocabulary check after the answer | 361 ms | 1,997 ms (1,642 ms second AI call) |
| Server total | 2.1 s | 3.3 s |

Requests from Japan enter Vercel in Osaka (`kix1`) and run in Washington (`iad1`). A challenge takes 5 ms on the server but 0.3–1.0 s round trip from Japan. Redis calls take 3–5 ms, so Redis is near `iad1`: moving only the function to Tokyo would make each of the ~5 Redis calls cross the Pacific. Sudachi warm-up on a cold instance takes about 13 s in the background.

Changes:
- App: `AppAttestClient` prefetches the next challenge after each signed request and uses it while it is under 4 minutes old (the server keeps challenges 5 minutes), so a translation skips the challenge round trip. Tests: `testNextRequestUsesTheChallengePrefetchedAfterThePreviousOne`, `testPrefetchedChallengeOlderThanFourMinutesIsReplaced`. On the phone, each launch now shows a second challenge request right after the warm-up's. On October 23 three Pro translations on the phone each used the prefetched challenge: the server logged each prefetch request between 23 ms after and 104 ms before the translation started, less than one Japan–Virginia round trip, so the translation didn't wait for it. The prefetched challenge lives in memory, so a relaunch fetches a new one. Ships in the next app build.
- Server: Apple's subscription status is reused for 10 minutes instead of 1 (a refund can take up to 10 minutes to end Pro); a proof trusted during an Apple outage is still rechecked after 1 minute. Test added; `npm test` 73 of 73. Committed in `41729c3` and deployed to production on October 23, 2026 at 01:13 JST from a clean checkout; kotobajapanese.com and transcriber-gamma.vercel.app both point at it, the challenge endpoint answers 200 and an unauthenticated translate 401. Checked on the phone on October 23, 09:27–09:30 JST, with sandbox Pro: three translations on the new deployment and the same server instance spent 376 ms, 2.8 ms and 3.1 ms outside the timed steps (the Apple lookup has no timing of its own, so this gap is how it shows). The first looked Apple up; the second (58 s later) and the third (3 minutes later, past the old 1-minute window) reused its answer. The three test history entries were deleted.

App tests on the iPhone after these changes: 166 ran, 160 passed; the 6 failures are the known `DictionaryDatabaseSearchTests`.

Model: `deepseek-flash` has been DeepSeek-V4.1-Flash-1017 since October 17, 2026; DeepSeek updates it in place, and the API rejected `deepseek-flash-1017` and `deepseek-v4.1-flash-1017` on October 23. The timings above already ran on it. Translation quality on 1017 hasn't been checked with `scripts/eval-translation.mjs`.

Not done: the vocabulary second AI call (shows the vocabulary list up to 1.6 s later when it runs) and DeepSeek's 356–371 ms before streaming starts.

## Refined English off by default (October 23, 2026)

The owner asked for Refined English to be hidden unless turned on. `showCorrectedEnglish` now defaults to `false` in `ContentView.swift`, `SettingsView.swift` and `FavoritesView.swift`. A saved value still wins, so anyone who has touched the switch keeps their choice; the owner's phone had `true` saved. **Device ✅:** a temporary debug hook cleared the saved value (34 saved settings became 33, nothing else changed); Settings then showed Show corrected English off with Show furigana still on, and reopening "Good morning" from History showed no Refined English. The hook was removed and the phone reinstalled. Reply coach still starts from the corrected English when the server sends one. No unit test: the default is an `@AppStorage` literal.

## TestFlight build 4 check (October 23, 2026)

Installed 1.0 (4) from TestFlight on the iPhone 16 (324.2 MB). Passed: app data kept (history, Recent, dictionary history); Settings shows Version 1.0 (4) and Show corrected English off; a free translation ("Nice to meet you" → はじめまして) worked with no Refined English and the counter went from 5 to 4; dictionary search "neko" found 猫. Server logs: App Attest verified for the Release build, a second (prefetched) challenge at launch, and the translation used the prefetched challenge (the next one reached the server 4 ms before the translation started). Not checked: the paywall (Claude Code's permission check blocked opening it as a purchase action). Test entries (the translation and the "neko" dictionary search) were deleted.

## Automatic rating prompt (October 23, 2026, for 1.0.1)

Task: `docs/plans/rating-prompt-handoff.md`. The owner chose 3 successful translations rather than 5: free users get 5 a day, so the 5th would land on their last free translation, when the counter shows 0 left. `RatingPromptPolicy.swift` counts every translation that comes back complete, across days and plans, separately from the daily free count, and allows the prompt once per app version (`CFBundleShortVersionString`, kept in `UserDefaults`). The owner then chose to have a later version ask again only 2 weeks after the last request and after 3 more translations, following Apple's Human Interface Guidelines ("Consider allowing at least a week or two between requests, prompting again after people demonstrate additional engagement"). Without that rule, an update could ask on the user's first translation, days after the last request. `ContentView` calls it where a translation succeeds, waits 2 seconds, and calls `requestReview()` only if nothing else is on screen: the paywall, Settings, Favorites, History, the dictionary, a word page, the reply coach, the AI agreement sheet, onboarding, the keyboard, a recording, or another translation. If something is, the next successful translation tries again. Nothing is offered for a rating, and the Settings "Rate on the App Store" row is unchanged. Not committed. The version is still 1.0 and the build number still 4.

Tests on the iPhone: full suite (same skips) with the first version of the policy: 172 ran, 166 passed; the 6 failures are the known `DictionaryDatabaseSearchTests`. After the repeat rule was added (only `RatingPromptPolicy.swift` and its tests changed): `RatingPromptPolicyTests`, 8 of 8 passed. The repeat rule wasn't checked on the phone, because it needs 2 weeks to pass.

**Device ✅** (free plan, Debug build installed with `devicectl`, no uninstall): after translation 1 ("Where is the station?") and translation 2 ("I would like a coffee, please.") no prompt appeared. After translation 3 ("What time does the store open?"), "Enjoying Kotoba? Tap a star to rate it on the App Store." appeared over the translation, with 5 stars and Not Now. It was closed with Not Now, and the 3 test entries were deleted from History. 1 free translation is left for October 23. Not checked on the phone: that a later translation in the same version shows no second prompt (this would use the last free translation; `testReviewIsRequestedAtMostOncePerVersion` covers it), and TestFlight, where Apple never shows the prompt. The phone now has a count of 3 and version "1.0" recorded, but no request date (that build didn't save one), so further 1.0 Debug builds won't show the prompt again, and the first successful translation in 1.0.1 will.

## To test, in this order

1. **Purchases:** Restore Purchases (Kotoba should stay Pro, no error).
2. **Favorites:** the Words tab; flashcard decks (create, rename, delete); add a card by hand ("Save and add another"); delete a card; study a deck (mark knew or missed, "Review the N you missed", "Study again", shuffle, previous card).
3. **Translate:** the other tones (Formal, Gen Z slang, Osaka-ben, Casual keigo, Keigo formal, Strict keigo, Easy Japanese, Neutral); custom context; Copy Japanese and Copy Refined English; saving a key-vocabulary word; Cancel and Try again; the 500-character limit; tapping a Recent phrase.
4. **Reply coach:** Suggest another, Copy suggested reply, the practice conversation sheet (Start over, Clear, Conversation finished).
5. **History:** search, delete one item, reopen an old translation. Ask the owner before **Clear All History**, because it erases real history.
6. **Dictionary:** Japanese and English search, handwriting input, search history, examples, related words, Listen and Save word, the kanji detail page (stroke diagrams), swipe back, searching "tako" (octopus easter egg).
7. **Settings:** theme System/Light/Dark, Show furigana and Show corrected English switches, Translate button style, the 4 flashcard display options, Contact us (don't send mail), Rate, Terms, Credits, Withdraw translation agreement and then turning it back on. Put every setting back the way it was.
8. **Import (needs files):** make small test files (an Anki `.apkg`, a `.csv`, a `.tsv`, and a Quizlet-style tab text for Paste from Clipboard), have the owner AirDrop them to the phone, then test column matching, new vs existing deck, "Update existing cards", duplicates. Import code: `AudioTranscriber/AudioTranscriber/FlashcardImport.swift`; accepted types: `FavoritesView.swift:628`.
9. Optional: the Siri/Shortcuts action "Toggle Recording with Kotoba" (`RecordIntent.swift`).

## Rules learned today

- The iphone-use element tree is XCUITest's view, not VoiceOver's. Don't report VoiceOver bugs from it.
- Don't operate payment confirmation sheets; the owner confirms purchases.
- `wait_task` for Codex was blocked by the permission check; use `get_task` when the owner asks.
- Record results in `AudioTranscriber/APP_READINESS_TODO.md` (the "Run full smoke test on physical device" item).
- If `phone_status` says the iPhone is neither on USB nor on a CoreDevice Wi-Fi tunnel, plug it in with USB and unlock it; on October 23 the Wi-Fi tunnel kept dropping and USB fixed it.

## After testing

The App Store Connect side is ready except attaching a build. Build 1.0 (3), with the Session 3 fixes, was uploaded on October 22, 2026. On October 23 the owner chose build 1.0 (4) for the first submission instead: it adds the challenge prefetch and Refined English off by default. Build 4 was uploaded and checked from TestFlight, then submitted for App Review on October 23, 2026 at 13:49 JST together with the Kotoba Pro group and both subscriptions. Status: Waiting for Review; release is automatic on approval. If Apple rejects it, read the App Review message, fix, and resubmit.
