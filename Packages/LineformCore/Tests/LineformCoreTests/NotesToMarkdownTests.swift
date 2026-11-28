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

        - passport
        - charger
            - the long cable
        1. call the bank
        2. print tickets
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
}
