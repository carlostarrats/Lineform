import XCTest
@testable import LineformCore

final class NotesToMarkdownTests: XCTestCase {
    func testQuickNotesBecomeCleanMarkdown() {
        let notes = """
        Trip to Lisbon
        Book the flights early
        Ask Ana about the flat
        Packing:
        • passport
        • charger
          • the long cable
        1) call the bank
        2) print tickets
        [ ] renew the card
        """
        XCTAssertEqual(NotesToMarkdown.convert(notes), """
        # Trip to Lisbon

        Book the flights early

        Ask Ana about the flat

        ## Packing

        - [ ] passport
        - [ ] charger
            - [ ] the long cable
        - [ ] call the bank
        - [ ] print tickets
        - [ ] renew the card
        """)
    }

    func testAListEndsBeforeTheNextParagraph() {
        XCTAssertEqual(NotesToMarkdown.convert("- one\n- two\nthen this, after."), "- one\n- two\n\nthen this, after.")
    }

    func testBlankRunsCollapseAndEdgesTrim() {
        XCTAssertEqual(NotesToMarkdown.convert("\n\nfirst sentence.\n\n\n\nsecond.\n\n"), "first sentence.\n\nsecond.")
    }

    func testSentencesAndNumbersAreNotTakenForMarkers() {
        XCTAssertEqual(NotesToMarkdown.convert("It was -5° out.\n2026 was a long year.\nNote: call Sam."),
                       "It was -5° out.\n\n2026 was a long year.\n\nNote: call Sam.")
    }

    func testAnyMarkdownOfTheWritersOwnHidesTheOffer() {
        let plain = "Shopping\nmilk\neggs"
        XCTAssertTrue(NotesToMarkdown.isOffered(for: plain))
        for marked in ["# Shopping\nmilk", "Shopping\n**milk**", "Shopping\n> eggs", "see [it](https://a.b)",
                       "Shopping\n- [ ] milk", "a `b` c", "one\n---\ntwo", "_soft_ eggs"] {
            XCTAssertFalse(NotesToMarkdown.isOffered(for: marked), marked)
        }
    }

    func testPlainDashListsStillCountAsNotes() {
        XCTAssertTrue(NotesToMarkdown.isOffered(for: "Groceries\n- milk\n- eggs"))
        XCTAssertFalse(NotesToMarkdown.containsMarkdown("- milk\n* eggs\n1. bread"))
    }

    func testNothingToChangeOffersNothing() {
        XCTAssertFalse(NotesToMarkdown.isOffered(for: ""))
        XCTAssertFalse(NotesToMarkdown.isOffered(for: "   \n "))
        XCTAssertFalse(NotesToMarkdown.isOffered(for: "Just one sentence."))
        XCTAssertFalse(NotesToMarkdown.isOffered(for: "- milk\n- eggs"))
    }

    func testConvertedTextIsNotOfferedAgain() {
        let converted = NotesToMarkdown.convert("Trip\nflights\n• passport")
        XCTAssertFalse(NotesToMarkdown.isOffered(for: converted))
    }

    // MARK: - Sections (owner, 2026-11-28)

    func testToDoAndShoppingListsGetCheckboxes() {
        XCTAssertEqual(NotesToMarkdown.convert("To do\ncall the dentist\nfix the bike\n- pay rent"),
                       "# To do\n\n- [ ] call the dentist\n- [ ] fix the bike\n- [ ] pay rent")
        XCTAssertEqual(NotesToMarkdown.convert("Weekend\nRelax a bit.\nShopping list\nmilk\neggs\n[x] bread"),
                       "# Weekend\n\nRelax a bit.\n\n## Shopping list\n\n- [ ] milk\n- [ ] eggs\n- [x] bread")
        XCTAssertEqual(NotesToMarkdown.convert("Notes from Monday\n\nGroceries:\napples\npasta\n\nThat is all."),
                       "# Notes from Monday\n\n## Groceries\n\n- [ ] apples\n- [ ] pasta\n\nThat is all.")
    }

    func testThingsToKnowGetBullets() {
        XCTAssertEqual(NotesToMarkdown.convert("Things to know\nthe office opens at 9\nparking is free on Fridays"),
                       "# Things to know\n\n- the office opens at 9\n- parking is free on Fridays")
        // A plain label over short lines is a list too.
        XCTAssertEqual(NotesToMarkdown.convert("Trip\nGuests:\nAna\nLuis"), "# Trip\n\n## Guests\n\n- Ana\n- Luis")
    }

    func testTopTenAndStepsGetNumbers() {
        XCTAssertEqual(NotesToMarkdown.convert("Top 3 films\nAlien\nHeat\n- Ran"),
                       "# Top 3 films\n\n1. Alien\n2. Heat\n3. Ran")
        XCTAssertEqual(NotesToMarkdown.convert("Bread\nSteps:\nmix the flour\nlet it rise\nbake for 40 minutes"),
                       "# Bread\n\n## Steps\n\n1. mix the flour\n2. let it rise\n3. bake for 40 minutes")
    }

    func testCodeBecomesACodeBlock() {
        XCTAssertEqual(NotesToMarkdown.convert("Setup\nInstall it first.\n$ brew install node\n$ npm install\nThen open the app."),
                       "# Setup\n\nInstall it first.\n\n```bash\n$ brew install node\n$ npm install\n```\n\nThen open the app.")
        let python = "Python snippet\ndef greet(name):\n    print(name)\n\ngreet(\"Ana\")"
        XCTAssertEqual(NotesToMarkdown.convert(python),
                       "# Python snippet\n\n```python\ndef greet(name):\n    print(name)\n\ngreet(\"Ana\")\n```")
        XCTAssertEqual(NotesToMarkdown.convert("Fix\nfunction add(a, b) {\n  return a + b;\n}"),
                       "# Fix\n\n```javascript\nfunction add(a, b) {\n  return a + b;\n}\n```")
        // A heading that mentions code over prose stays prose.
        XCTAssertEqual(NotesToMarkdown.convert("Code review\nask Sam about the tests\nmerge on Friday"),
                       "# Code review\n\nask Sam about the tests\n\nmerge on Friday")
    }

    func testProseIsNeverTakenForCode() {
        for line in ["Import the photos from the trip", "let me know by Friday", "go to the store", "cat food and litter",
                     "class tomorrow at 9", "print the tickets", "if it rains, stay in {maybe}", "Call mom (tomorrow)"] {
            XCTAssertEqual(CodeGuess.strength(of: line), .none, line)
        }
    }

    func testQuotesBecomeBlockquotes() {
        XCTAssertEqual(NotesToMarkdown.convert("Monday\n“Simplicity is the ultimate sophistication.”\n— Leonardo da Vinci\nback to work"),
                       "# Monday\n\n> “Simplicity is the ultimate sophistication.”\n> — Leonardo da Vinci\n\nback to work")
        XCTAssertEqual(NotesToMarkdown.convert("\"Stay hungry, stay foolish\" - Steve Jobs"),
                       "> \"Stay hungry, stay foolish\"\n> — Steve Jobs")
        XCTAssertEqual(NotesToMarkdown.convert("Favorite quotes\nLess is more\nWell begun is half done"),
                       "# Favorite quotes\n\n> Less is more\n\n> Well begun is half done")
    }

    func testMathBecomesMath() {
        XCTAssertEqual(NotesToMarkdown.convert("Physics\nE = mc²\na² + b² = c²"),
                       "# Physics\n\n$$E = mc^2$$\n\n$$a^2 + b^2 = c^2$$")
        XCTAssertEqual(MathGuess.latex("x = (-b ± √(b² − 4ac)) / 2a"), "x = (-b \\pm \\sqrt{b^2 - 4ac}) / 2a")
        XCTAssertEqual(MathGuess.latex("3 × 4 ÷ 2 ≤ π"), "3 \\times 4 \\div 2 \\le \\pi")
        for prose in ["Meeting = 3pm with the team", "Budget is about 5 + change", "It was -5° out.", "x → y later"] {
            XCTAssertFalse(MathGuess.isEquation(prose), prose)
        }
    }

    func testLinksStayAsWrittenAndOpen() {
        XCTAssertEqual(NotesToMarkdown.convert("Links\nhttps://lineform.app\nwww.apple.com"),
                       "# Links\n\n- https://lineform.app\n- www.apple.com")
        XCTAssertEqual(MarkdownPreviewRenderer.openableURL("www.apple.com")?.absoluteString, "https://www.apple.com")
        XCTAssertEqual(MarkdownPreviewRenderer.openableURL("mailto:me@example.com")?.scheme, "mailto")
        for refused in ["notes.md", "javascript:alert(1)", "file:///etc/hosts", "https://"] {
            XCTAssertNil(MarkdownPreviewRenderer.openableURL(refused), refused)
        }
    }

    func testEveryConversionIsNotOfferedAgain() {
        for notes in ["To do\nmilk\neggs", "Top 3 films\nAlien\nHeat", "Setup\n$ npm install", "Physics\nE = mc²",
                      "Monday\n“Simplicity is the ultimate sophistication.”"] {
            XCTAssertFalse(NotesToMarkdown.isOffered(for: NotesToMarkdown.convert(notes)), notes)
        }
    }
}
