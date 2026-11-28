import XCTest
@testable import LineformCore

/// An announcement may carry a picture (`imageURL`, optional `imageDescription`). Most don't, and
/// an entry without one decodes exactly as before. A picture must be https on lineform.app.
final class AnnouncementImageTests: XCTestCase {
    private func decode(_ entries: String) throws -> [Announcement] {
        try XCTUnwrap(AnnouncementFeed.decode(Data(#"{"version":1,"announcements":[\#(entries)]}"#.utf8)))
    }

    func testAnEntryWithoutAPictureHasNone() throws {
        let announcement = try XCTUnwrap(decode(#"{"id":"a","title":"T","body":"B"}"#).first)
        XCTAssertNil(announcement.imageURL)
        XCTAssertNil(announcement.imageDescription)
    }

    func testAPictureOnLineformIsKept() throws {
        let entries = try decode(#"""
        {"id":"a","title":"T","body":"B","imageURL":"https://lineform.app/news/slides.png","imageDescription":"A slide"},
        {"id":"b","title":"T","body":"B","imageURL":"https://cdn.lineform.app/x.jpg"}
        """#)
        XCTAssertEqual(entries.map(\.id), ["a", "b"])
        XCTAssertEqual(entries[0].imageURL?.absoluteString, "https://lineform.app/news/slides.png")
        XCTAssertEqual(entries[0].imageDescription, "A slide")
        XCTAssertNil(entries[1].imageDescription)
    }

    func testABadPictureSkipsOnlyThatEntry() throws {
        let entries = try decode(#"""
        {"id":"http","title":"T","body":"B","imageURL":"http://lineform.app/x.png"},
        {"id":"elsewhere","title":"T","body":"B","imageURL":"https://example.com/x.png"},
        {"id":"lookalike","title":"T","body":"B","imageURL":"https://evil-lineform.app/x.png"},
        {"id":"orphanText","title":"T","body":"B","imageDescription":"No picture"},
        {"id":"ok","title":"T","body":"B"}
        """#)
        XCTAssertEqual(entries.map(\.id), ["ok"])
    }

    func testThePictureSurvivesTheCache() throws {
        let original = try decode(#"{"id":"a","title":"T","body":"B","imageURL":"https://lineform.app/x.png","imageDescription":"D"}"#)
        let data = try XCTUnwrap(AnnouncementFeed.encode(original))
        XCTAssertEqual(AnnouncementFeed.decode(data), original)
    }
}
