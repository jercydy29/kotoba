# App Store search research for Kotoba (October 23, 2026)

Question from the owner: before submitting version 1.0, do we need any tags, keywords, or anything else that helps more people find Kotoba?

Status: version 1.0 sits in an unsubmitted draft (build 4, the Kotoba Pro group, monthly and yearly). On October 23 the owner approved items 1–3 and Codex saved them: the recommended keywords, Reference as the secondary category (it was empty), and the free-trial sentence in the description (it was missing). The description's Privacy Policy link was then changed from `transcriber-gamma.vercel.app/privacy` to `https://kotobajapanese.com/privacy`. Item 4 was built in another session (`42a5c51`) for version 1.0.1.

## Short answer

Apple has no "tags" field you fill in. App Store search uses four things you control: the **app name**, **subtitle**, **keyword field**, and **categories**. Then it uses user behavior: **downloads, ratings, and reviews** ([Apple](https://developer.apple.com/app-store/search/)).

Do before submitting, because the name, subtitle, and keywords lock once the version is submitted (until the next version):

1. **Fix the keyword field.** It repeats 2 words from the subtitle, which Apple tells you not to do. Proposed replacement is below (about 2 minutes).
2. **Check the secondary category.** Apple indexes it for search. "Reference" fits Kotoba's dictionary. Currently only "Education" is recorded in our notes.
3. **Check the description mentions the 1-week free trial** on the monthly plan. `docs/appstore-listing.md` says to add it if a trial is offered, and App Store Connect shows one. It doesn't affect search, but App Review looks for clear trial terms.

Do after launch (no rush):

4. Add an automatic rating prompt in version 1.0.1. Apple says ratings and reviews can influence search ranking.
5. Optional later: Spanish (Mexico) keywords for extra US search coverage, custom product pages tied to keywords, and Apple Ads.

## 1. What Apple officially says

From Apple's "App Store search" page for developers ([source](https://developer.apple.com/app-store/search/)):

- "Search results are based on a number of factors, including text relevance (matches for your app's title, subtitle, keywords, and primary category), as well as user behavior (downloads, ratings and reviews, and more)."
- "Your primary category and optional secondary category are indexed by our search algorithm."
- Keyword field: "Keywords are limited to 100 characters total, with terms separated by commas and no spaces."
- "Don't repeat any words included in your app name, subtitle, or category."
- Avoid "plurals of words you've already included, such as 'climbs' and 'climb,' as these are considered duplicates."
- Don't include competing app names, trademarks, or terms that aren't relevant to the app.
- "Promotional text doesn't affect your app's search ranking."
- "Ratings and reviews appear on your product page and in search results, and can influence how your app ranks in App Store search."
- The small tags shown under apps in search results "are generated using large language models (LLMs) based on the metadata you've provided." There's nothing to fill in. They come from the name, subtitle, description, and other metadata.

App Review Guideline 2.3.7 adds: choose keywords "that accurately describe your app," and don't pack metadata "with trademarked terms, popular app names, pricing information, or other irrelevant phrases" ([guidelines](https://developer.apple.com/app-store/review/guidelines/)).

## 2. Kotoba's metadata against those rules

| Field | Current value | Verdict |
|---|---|---|
| Name (30) | Kotoba: Japanese Translator | Good. "Japanese" and "Translator" are the main search words for this kind of app. |
| Subtitle (30) | Speak, translate, and learn | Fine. Indexed words: speak, translate, learn. |
| Keywords (100) | `nihongo,furigana,kanji,dictionary,flashcards,learn,hiragana,katakana,jlpt,keigo,phrases,study,speak` (99) | **"learn" and "speak" repeat the subtitle**, so they're wasted (12 characters). |
| Primary category | Education | Good. Competitors in this space use it too. |
| Secondary category | Not recorded in our notes | **Check.** Reference would be indexed for words like "reference" and fits the dictionary. |
| Promotional text | Set | Not indexed for search (Apple). Can be changed any time without review. |
| Description | Set | Not indexed for search on iOS, according to several ASO sources ([AppTweak](https://www.apptweak.com/en/aso-blog/how-to-optimize-your-ios-keyword-field), [ASO Mobile](https://asomobile.net/en/blog/app-store-listing-2026-what-actually-affects-rankings/)). Matters for people who read it. |

The keyword values come from `docs/appstore-listing.md`. Codex should confirm the live value before changing it.

Every remaining keyword matches a real feature: the dictionary tags JLPT levels and handles romaji and katakana (`DictionaryDatabase.swift`, `DictionaryView.swift`), and the tone choices include keigo.

## 3. Proposed keyword field

**Recommended (exactly 100 characters):**

```
nihongo,furigana,kanji,dictionary,flashcard,hiragana,katakana,jlpt,keigo,phrase,study,english,romaji
```

What changed:

- Removed **learn** and **speak** (already in the subtitle).
- Added **english**. App Store search combines words across the name, subtitle, and keywords, so "english" + "Japanese" + "Translator" covers searches such as "english to japanese translator" and "japanese english dictionary". The only volume data found is for Google Play: there, "english to japanese translator" has low competition (difficulty 7 of 100) compared with "japanese" alone (72) ([asotools](https://asotools.io/app-store-keywords/japanese)). That's a hint for Apple's store, not proof.
- Added **romaji**. Kotoba shows readings and the dictionary accepts romaji input.
- Singular **flashcard** and **phrase** instead of the plurals, to make room. Apple treats a word and its plural as duplicates. Most ASO sources say the singular also matches the plural search, but that's vendor consensus, not Apple's wording ([Adalo](https://studio.adalo.com/blog/app-store-keywords-field), [MobileAction](https://www.mobileaction.co/blog/ios-keywords-field/)).

**Alternative (100):** swap "study" for "japan", if travel searches ("japan phrases", "japan travel") matter more than "study japanese":

```
nihongo,furigana,kanji,dictionary,flashcard,hiragana,katakana,jlpt,keigo,phrase,english,romaji,japan
```

Not added on purpose: competitor names (Duolingo, Anki, Google Translate, and so on). Apple forbids them, and they risk rejection.

## 4. Good news: the English keywords also count in Japan

Many likely Kotoba users live in Japan. In tests by AppTweak and Phiture, the **Japan storefront indexes the English (U.S.) localization** alongside Japanese ([AppTweak](https://www.apptweak.com/en/aso-blog/how-to-benefit-from-cross-localization-on-the-app-store)). So the same name, subtitle, and keywords help in both the US and Japanese App Stores. No action needed.

Caveat: the test dates from 2022 (page updated November 2025), and Apple doesn't publish this list.

## 5. After launch, ranked by value

1. **Rating prompt (version 1.0.1).** Kotoba only has a Rate link in Settings; it never asks. Apple's `requestReview` shows at most 3 prompts per user per year. It shouldn't be called from a button tap, and it does nothing in TestFlight ([Apple docs](https://developer.apple.com/documentation/storekit/skstorereviewcontroller/requestreview())). Ask after a success moment, for example the 5th successful translation. Never offer a reward for ratings: Guideline 3.2.2(x) and section 3 forbid forcing or manipulating reviews.
2. **Get early ratings honestly.** Ask TestFlight testers and friends to rate once it's live. Don't use paid or incentivized reviews (Apple can remove the developer account).
3. **Spanish (Mexico) localization (optional).** The US storefront also indexes Spanish (Mexico) and several other localizations, so a second keyword field there gives roughly 100 more characters of US search coverage ([AppTweak](https://www.apptweak.com/en/aso-blog/how-to-benefit-from-cross-localization-on-the-app-store), [Sonar](https://trysonar.app/blog/app-store-keyword-field)). Trade-off: people whose device is set to Spanish (Mexico) see that localization, so its text should still make sense. It would ship with a future version.
4. **Custom product pages with keywords.** Since 2025 you can attach keywords from your keyword field to a custom product page, so a search such as "kanji" shows screenshots made for that query ([Apple](https://developer.apple.com/app-store/search/), [Phiture](https://phiture.com/blog/keyword-based-custom-product-pages-cpps-arrive-in-app-store-connect/)). Worth trying once there's traffic data in App Analytics.
5. **Apple Ads (paid).** Optional. Useful for buying installs on "japanese translator" while organic rank builds up.

## 6. Claims that didn't hold up

- **Screenshot captions as keywords.** Some 2025–2026 blogs say Apple reads screenshot text for search ([Appfigures](https://appfigures.com/resources/guides/app-store-algorithm-update-2025)). A test of 64 caption phrases across 8 apps found no clear effect ([summary](https://appscreenshotstudio.com/blog/how-apple-ocr-indexes-app-store-screenshot-text-2026)). Kotoba's screenshots don't need changing for this.
- **The description affecting iOS search.** Not supported. Apple lists only the name, subtitle, keywords, and categories.

## 7. Competitors

| App | Name / subtitle | Category | Ratings |
|---|---|---|---|
| Japanese Translator + (Ascendo) | "Japanese Translator +" / "Translate Photos Voice Text" | Education | 5.0 from 1 (US) |
| Takoboto | "Japanese Dictionary Takoboto" / "Japanese language study tool" | Education | 4.7 from 57 |
| Shirabe Jisho | "Shirabe Jisho" | Not checked | 4.9 from about 8,259 (one listing) |

Sources: [Japanese Translator +](https://apps.apple.com/us/app/japanese-translator/id1298588740), [Takoboto](https://apps.apple.com/app/id6743079369), [Shirabe Jisho](https://apps.apple.com/app/id1005203380).

Takeaways: the strong players put the main search phrase ("Japanese Dictionary", "Japanese Translator") in the name, as Kotoba already does, and use Education. Shirabe Jisho's lead comes from thousands of ratings, which is the gap Kotoba closes over time with item 1 in section 5.

## 8. Limits of this research

- Most detail beyond Apple's own page comes from ASO vendors (AppTweak, MobileAction, Phiture, Appfigures). Treat their numbers as estimates.
- No Apple search-volume data for our exact phrases was found. Apple Ads shows a popularity score per keyword once an Apple Ads account exists.
- Kotoba's live keyword field, secondary category, and description weren't re-read for this report.

## Sources

- Apple: [App Store search](https://developer.apple.com/app-store/search/), [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), [requestReview()](https://developer.apple.com/documentation/storekit/skstorereviewcontroller/requestreview())
- Localization indexing: [AppTweak cross-localization](https://www.apptweak.com/en/aso-blog/how-to-benefit-from-cross-localization-on-the-app-store), [MobileAction cross-localization](https://www.mobileaction.co/blog/app-store-cross-localization/)
- Keyword field: [AppTweak](https://www.apptweak.com/en/aso-blog/how-to-optimize-your-ios-keyword-field), [MobileAction](https://www.mobileaction.co/blog/ios-keywords-field/), [Adalo](https://studio.adalo.com/blog/app-store-keywords-field), [Sonar](https://trysonar.app/blog/app-store-keyword-field), [Appfigures keyword teardown](https://appfigures.com/resources/videos/live-keyword-list-teardown-aso)
- Ranking factors: [ASO Mobile 2026](https://asomobile.net/en/blog/app-store-listing-2026-what-actually-affects-rankings/), [SplitMetrics](https://splitmetrics.com/blog/apple-app-store-ranking-factors/), [AppTweak](https://www.apptweak.com/en/aso-blog/app-store-ranking-factors), [Gummicube on subtitles](https://www.gummicube.com/blog/placing-keywords-in-your-apps-ios-subtitle-why-it-matters)
- Custom product pages: [Phiture](https://phiture.com/blog/keyword-based-custom-product-pages-cpps-arrive-in-app-store-connect/), [AppTweak WWDC25](https://www.apptweak.com/en/aso-blog/apple-wwdc-2025-recap)
- Screenshot text: [Appfigures](https://appfigures.com/resources/guides/app-store-algorithm-update-2025), [App Screenshot Studio](https://appscreenshotstudio.com/blog/how-apple-ocr-indexes-app-store-screenshot-text-2026)
- Search volume hint (Google Play): [asotools "japanese"](https://asotools.io/app-store-keywords/japanese)
- Ratings prompts: [CleverTap](https://clevertap.com/blog/improve-ios-app-ratings-with-skstorereviewcontroller/)
