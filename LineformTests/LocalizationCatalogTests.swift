import XCTest

/// Reads the .xcstrings source files from the repo (via #filePath), not the built
/// bundle — the gates protect the committed catalogs.
final class LocalizationCatalogTests: XCTestCase {
    private static let languages = ["es", "fr", "de", "ja", "zh-Hans"]

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)          // …/LineformTests/LocalizationCatalogTests.swift
            .deletingLastPathComponent()          // …/LineformTests
            .deletingLastPathComponent()          // repo root
    }

    /// "Localizable" is the app catalog plus the LineformCore package catalog, which holds the
    /// strings that moved with their code, so every gate below still covers them. A key kept in
    /// both carries the same entry in each.
    private func catalog(_ name: String) throws -> [String: [String: Any]] {
        var strings = try strings(at: "Lineform/\(name).xcstrings")
        if name == "Localizable" {
            let package = try self.strings(at: "Packages/LineformCore/Sources/LineformCore/Resources/Localizable.xcstrings")
            strings.merge(package) { app, _ in app }
        }
        return strings
    }

    private func strings(at path: String) throws -> [String: [String: Any]] {
        let url = repoRoot().appendingPathComponent(path)
        let data = try Data(contentsOf: url)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(root["strings"] as? [String: [String: Any]])
    }

    private func translation(_ entry: [String: Any], _ language: String) -> String? {
        let localizations = entry["localizations"] as? [String: [String: Any]]
        let unit = localizations?[language]?["stringUnit"] as? [String: Any]
        // Plural entries nest under "variations"; any translated variation counts as present.
        if unit == nil, let variations = localizations?[language]?["variations"] as? [String: Any],
           let plural = variations["plural"] as? [String: [String: Any]],
           let anyForm = plural.values.first?["stringUnit"] as? [String: Any] {
            return anyForm["value"] as? String
        }
        return unit?["value"] as? String
    }

    /// `%#@token@` stands for the token's `argNum`-th argument formatted with its
    /// `formatSpecifier`. Expanding it lets an explicit-substitution translation be compared
    /// against its key on the same terms as a plain one — the gate gets stronger, not looser:
    /// it now asserts every source argument is consumed exactly once.
    private func expandingSubstitutions(_ value: String, _ localization: [String: Any]) -> String {
        guard let subs = localization["substitutions"] as? [String: [String: Any]] else { return value }
        var expanded = value
        for (token, spec) in subs {
            guard let argNum = spec["argNum"] as? Int,
                  let fmt = spec["formatSpecifier"] as? String else { continue }
            expanded = expanded.replacingOccurrences(of: "%#@\(token)@", with: "%\(argNum)$\(fmt)")
        }
        return expanded
    }

    /// EVERY translated string a language contributes for one key. `translation`'s
    /// `plural.values.first` picked an arbitrary form, so drift in the others was invisible.
    private func translations(_ entry: [String: Any], _ language: String) -> [String] {
        guard let loc = (entry["localizations"] as? [String: [String: Any]])?[language] else { return [] }
        var out: [String] = []
        if let v = (loc["stringUnit"] as? [String: Any])?["value"] as? String {
            out.append(expandingSubstitutions(v, loc))
        }
        if let plural = (loc["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]] {
            out += plural.values.compactMap { ($0["stringUnit"] as? [String: Any])?["value"] as? String }
                                .map { expandingSubstitutions($0, loc) }
        }
        return out
    }

    private func isTranslatable(_ entry: [String: Any]) -> Bool {
        (entry["shouldTranslate"] as? Bool) ?? true
    }

    func testEveryKeyIsTranslatedInEveryLanguage() throws {
        for name in ["Localizable", "InfoPlist", "AppShortcuts"] {
            let strings = try catalog(name)
            for (key, entry) in strings where isTranslatable(entry) {
                for language in Self.languages {
                    XCTAssertNotNil(translation(entry, language),
                                    "\(name): '\(key)' missing \(language)")
                }
            }
        }
    }

    /// `catalog("Localizable")` keeps the app's copy of a key that is in both catalogs, so every
    /// other gate checks only that copy. The package's copy is what package code draws; it must
    /// not drift from the app's.
    func testKeysInBothCatalogsCarryIdenticalLocalizations() throws {
        let app = try strings(at: "Lineform/Localizable.xcstrings")
        let package = try strings(at: "Packages/LineformCore/Sources/LineformCore/Resources/Localizable.xcstrings")
        for key in Set(app.keys).intersection(package.keys).sorted() {
            let appEntry = app[key]!, packageEntry = package[key]!
            XCTAssertEqual(appEntry["localizations"] as? NSDictionary, packageEntry["localizations"] as? NSDictionary,
                           "'\(key)' has different localizations in the app and package catalogs")
            XCTAssertEqual(isTranslatable(appEntry), isTranslatable(packageEntry),
                           "'\(key)' has a different shouldTranslate in the app and package catalogs")
        }
    }

    func testFormatSpecifiersMatchAcrossLanguages() throws {
        let pattern = try NSRegularExpression(pattern: #"%(\d+\$)?(lld|@|d|ld|lu|f|s)"#)
        /// argument index → conversion. A bare specifier takes the next implicit position;
        /// `%2$lld` names its own. Comparing maps is what lets a substituted translation —
        /// which must use positional specifiers — validate against an implicitly-numbered key.
        func specifierMap(_ s: String) -> [Int: String] {
            var map: [Int: String] = [:]; var next = 1
            for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                let conversion = String(s[Range(m.range(at: 2), in: s)!])
                if m.range(at: 1).location != NSNotFound,
                   let n = Int(String(s[Range(m.range(at: 1), in: s)!]).dropLast()) { map[n] = conversion }
                else { map[next] = conversion; next += 1 }
            }
            return map
        }
        for name in ["Localizable", "InfoPlist", "AppShortcuts"] {
            for (key, entry) in try catalog(name) where isTranslatable(entry) {
                let source = specifierMap(key)
                for language in Self.languages {
                    for value in translations(entry, language) {
                        XCTAssertEqual(specifierMap(value), source,
                                       "\(name): '\(key)' \(language) placeholder drift")
                    }
                }
            }
        }
    }

    // Keys whose English is a whole glossary term used in a different sense may
    // be exempted here, with a comment saying why.
    //
    // This is a static, not a local, so `testEveryGlossaryExemptionStillNamesACatalogKey` can
    // reach it: an exemption that stops matching a real key silences the consistency check for
    // that string with nothing to notice it. The display-width ceiling makes rewording these
    // strings likely, so the risk is not theoretical.
    private static let glossaryExemptions: Set<String> = [
        // Three keys use "write" as the ordinary verb, not as the name of Write mode. The
        // glossary rendering is a NOUN in every language ("Escritura", "Écriture",
        // "Schreiben", "執筆", "写作"), so forcing it in here would replace a natural verb
        // clause with the mode's label — "mientras escribes" would have to become
        // "durante la Escritura", and "Lineform no ha podido escribir" would claim the app
        // failed at the mode rather than at the file write. The mode itself is carried by
        // the "Write" and "Toggle Write / Read" keys, which are NOT exempt.
        "Highlights the current line while you write.",
        "Keeps the current line centered as you write.",
        "Lineform couldn’t write “%@”. Choose a different location and try again.",
        // The VoiceOver label on the rendered text view. It describes what the user is
        // reading, and is never mapped back to a menu item the way a mode name is, so
        // German takes its natural compound "Markdown-Leseansicht" — the rule would have
        // forced the stiff "Markdown-Ansicht „Lesen“" for the sake of four literal
        // letters. The other four languages still carry the glossary term unforced.
        "Markdown read view",
        // The glossary's "Tab" is the document tab (Pestaña / Onglet / タブ / 标签页). The
        // Markdown reference's "Tab" is the keycap, which stays "Tab" in every language.
        "Tab",
        // Same keycap, second sighting: the hyphen in "Shift-Tab" is a word boundary, so the
        // document-tab term matches inside it. Exemptions are matched on the WHOLE key, so
        // the "Tab" entry above does not cover this one — it needs its own. "Shift-Tab" is a
        // key combination printed on the keyboard and is reproduced verbatim in all five
        // languages; translating it would name a UI element that does not exist.
        // Note the cost: an exemption is matched on the WHOLE key, so it silences the
        // glossary check for EVERY term in that string, not just the one that collided.
        "Inside a table, moves to the next cell. Shift-Tab goes back.",
        // The Mac's first-launch "what you get" card reuses the iPhone first run's four points,
        // word for word and with the iPhone's approved translations (owner, 2026-11-25, §32).
        // "Read" here is the ordinary verb ("made to be read", "read aloud"), not Read mode, so
        // the mode's noun ("Lectura", "Lecture", "閲覧") would be wrong in these sentences.
        "Made to be read",
        "Reading themes, accessible fonts and read aloud.",
        // The review card (2026-11-30): "write" a review is the ordinary verb, not Write mode.
        "Write a review",
        // "Read" as the ordinary verb again, not Read mode: a note that could not be read from
        // disk, and a "read-only" API key. The mode's noun would be wrong in both.
        "That note couldn't be read.",
        "The key wasn't accepted. A read-only or restricted key can't send requests: use a key that can.",
    ]

    /// An exemption names a catalog key VERBATIM, so a reworded key leaves a dead entry behind and
    /// the new wording quietly loses glossary checking — silently, because every other gate stays
    /// green. `LocalizationSourceSweepTests` has the same rule for its own allowlists; this list
    /// was outside every liveness gate, and this branch added a whole key to it.
    func testEveryGlossaryExemptionStillNamesACatalogKey() throws {
        let strings = try catalog("Localizable")
        for exemption in Self.glossaryExemptions {
            guard let entry = strings[exemption] else {
                XCTFail("glossary exemption '\(exemption)' is not a catalog key any more — "
                        + "reword the entry to match, or delete it")
                continue
            }
            XCTAssertTrue(isTranslatable(entry),
                          "glossary exemption '\(exemption)' names a key the glossary check would "
                              + "skip anyway — delete it")
        }
    }

    func testGlossaryTermsTranslateConsistently() throws {
        let glossaryURL = repoRoot().appendingPathComponent("docs/notes/lineform-glossary.json")
        let glossary = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: glossaryURL)) as? [String: [String: String]])
        let exemptions = Self.glossaryExemptions

        // Whole-word matching, not substring: "Tab" must not match "Table" and
        // "Read" must not match "Reading & Accessibility".
        func containsWholeWord(_ text: String, _ term: String) -> Bool {
            guard let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: term))\\b",
                options: .caseInsensitive) else { return false }
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }

        let strings = try catalog("Localizable")
        for (term, translations) in glossary {
            for (key, entry) in strings
            where isTranslatable(entry) && containsWholeWord(key, term) && !exemptions.contains(key) {
                for language in Self.languages {
                    guard let value = translation(entry, language),
                          let expected = translations[language] else { continue }
                    XCTAssertTrue(
                        value.localizedCaseInsensitiveContains(expected),
                        "'\(key)' \(language): expected glossary term '\(expected)' in '\(value)'")
                }
            }
        }
    }

    func testPluralCategoriesFollowEachLanguagesRules() throws {
        // es/fr/de need `one` AND `other`. ja/zh-Hans have no singular category at all —
        // an inherited `one` from a copy-paste is silently dead weight that never fires.
        let required: [String: Set<String>] = [
            "es": ["one", "other"], "fr": ["one", "other"], "de": ["one", "other"],
            "ja": ["other"], "zh-Hans": ["other"],
        ]
        for (key, entry) in try catalog("Localizable") where isTranslatable(entry) {
            guard let locs = entry["localizations"] as? [String: [String: Any]] else { continue }
            for (language, expected) in required {
                if let plural = (locs[language]?["variations"] as? [String: Any])?["plural"]
                    as? [String: [String: Any]] {
                    XCTAssertEqual(Set(plural.keys), expected, "'\(key)' \(language) plural categories")
                }
                // A multi-argument counted string keeps its plurals one level down, inside each
                // substitution variable. Without this the gate walks straight past exactly the
                // two keys it was written for: dropping `chars` back to a bare "%2$lld
                // caractères" would restore a sibling of the original French/Spanish defect
                // with every other gate still green.
                for (token, spec) in (locs[language]?["substitutions"] as? [String: [String: Any]] ?? [:]) {
                    guard let plural = (spec["variations"] as? [String: Any])?["plural"]
                            as? [String: [String: Any]] else {
                        // `XCTFail` returns Void, so `return XCTFail(…)` returned from the whole
                        // TEST — the first offending key silently ended the sweep and every key
                        // after it went unchecked.
                        XCTFail("'\(key)' \(language) substitution '\(token)' has no plural")
                        continue
                    }
                    XCTAssertEqual(Set(plural.keys), expected,
                                   "'\(key)' \(language) substitution '\(token)' plural categories")
                }
            }
        }
    }

    /// The shape of the two multi-argument counted strings, pinned by name. The gate above
    /// checks whatever variables it finds; this checks that the right variables EXIST, and
    /// that each one binds the argument it is named for — one per counted argument in the
    /// languages that inflect, none at all in the two that do not.
    ///
    /// Both of the mutations that motivated this are invisible to a gate that only inspects
    /// the variables already present and well-formed: DELETING one (collapsing back to a
    /// single variable) leaves nothing to iterate over, and SWAPPING their `argNum`s leaves
    /// two perfectly well-formed variables wired to each other's numbers.
    func testMultiArgumentCountedStringsVaryEveryArgumentIndependently() throws {
        let strings = try catalog("Localizable")
        for key in ["%lld words — %lld characters",
                    "Document contains %lld words and %lld characters"] {
            let entry = try XCTUnwrap(strings[key], "'\(key)' is no longer in the catalog")
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])

            for language in ["es", "fr", "de"] {
                let subs = try XCTUnwrap(locs[language]?["substitutions"] as? [String: [String: Any]],
                                         "'\(key)' \(language) lost its substitutions")
                XCTAssertEqual(Set(subs.values.compactMap { $0["argNum"] as? Int }), [1, 2],
                               "'\(key)' \(language) must vary BOTH counted arguments independently")
                // Which token binds WHICH argument, not merely that both indices are spoken
                // for. Swapping the two — names and text left in place — satisfies every
                // other check here and prints the character count beside "mot(s)" and the
                // word count beside "caractère(s)": the wrong number under the wrong noun,
                // worse than the inflection bug this whole round started from.
                XCTAssertEqual(subs["words"]?["argNum"] as? Int, 1,
                               "'\(key)' \(language) 'words' must bind argument 1")
                XCTAssertEqual(subs["chars"]?["argNum"] as? Int, 2,
                               "'\(key)' \(language) 'chars' must bind argument 2")
            }
            // ja and zh-Hans have no plural category, so a variable there would be a
            // single-branch indirection that never chooses anything.
            for language in ["ja", "zh-Hans"] {
                XCTAssertNil(locs[language]?["substitutions"],
                             "'\(key)' \(language) has no plural category to substitute on")
                XCTAssertNil(locs[language]?["variations"],
                             "'\(key)' \(language) has no plural category to vary on")
                XCTAssertNotNil((locs[language]?["stringUnit"] as? [String: Any])?["value"],
                                "'\(key)' \(language) must be a plain stringUnit")
            }
        }
    }
}
