import XCTest
#if canImport(MarketplaceKit)
import enum MarketplaceKit.AppDistributor
#endif
@testable import Runner

final class LibraryRecordingTests: XCTestCase {
  private func recording(_ id: String, title: String = "good 4 u", artist: String = "Olivia Rodrigo",
                         album: String = "SOUR", seconds: Double = 178) -> LibraryRecording {
    LibraryRecording(id: id, title: title, artist: artist, album: album, seconds: seconds)
  }

  func testVerifiedIDWinsOverDuplicateAndAlbumLabelChange() throws {
    let saved = recording("18446744073709551323")
    let copies = [recording("123"), recording(saved.id, album: "SOUR (Deluxe)")]
    XCTAssertEqual(try saved.matchIndex(in: copies), 1)
  }

  func testPlaylistUsesSongIdentityAcrossReordersAndRejectsLookalikes() throws {
    var row: [String: Any] = [
      "id": "i.original", "librarySongId": "i.original", "libraryPlaylistId": "p.ride",
      "title": "good 4 u", "artist": "Olivia Rodrigo", "album": "SOUR", "seconds": NSNumber(value: 178),
    ]
    let saved = try LibraryRecording(row)
    XCTAssertEqual(saved.lookupID, "i.original")
    XCTAssertEqual(saved.playlistID, "p.ride")
    let other = recording("i.other")
    let chosen = recording("i.original")
    XCTAssertEqual(try saved.matchIndex(in: [other, chosen]), 1)
    XCTAssertEqual(try saved.matchIndex(in: [chosen, other]), 0)
    XCTAssertThrowsError(try saved.matchIndex(in: [other])) {
      XCTAssertEqual($0 as? TransportError, .selectionMissing)
    }
    row["libraryRating"] = "Clean"
    let clean = try LibraryRecording(row)
    var changed = chosen
    changed.rating = "Explicit"
    XCTAssertFalse(clean.identifies(changed))
    XCTAssertTrue(clean.identifies(chosen)) // The lookup may omit the rating.
    row["librarySongId"] = "0"
    XCTAssertThrowsError(try LibraryRecording(row)) {
      XCTAssertEqual($0 as? TransportError, .missing)
    }
  }

  func testOldIDFindsOneRecordingWithoutDependingOnThePicker() throws {
    let saved = recording("10")
    let copies = [
      recording("10", artist: "Another artist"),
      recording("20", album: "Other release"),
      recording("30", title: "GOOD  4 U ", artist: "olivia rodrigo", seconds: 177.6),
    ]
    XCTAssertEqual(try saved.matchIndex(in: copies), 2)
  }

  func testRecoveryDoesNotGuessBetweenRecordings() {
    let saved = recording("10")
    XCTAssertThrowsError(try saved.matchIndex(in: [recording("11"), recording("12")])) {
      XCTAssertEqual($0 as? TransportError, .ambiguous)
    }
    let versions = [recording("11", seconds: 175), recording("12", album: "Live")]
    XCTAssertThrowsError(try saved.matchIndex(in: versions)) {
      XCTAssertEqual($0 as? TransportError, .differentRecording)
    }
    XCTAssertThrowsError(try saved.matchIndex(in: [recording("10", title: "Different track")])) {
      XCTAssertEqual($0 as? TransportError, .noMatch)
    }
    XCTAssertThrowsError(try saved.matchIndex(in: [])) {
      XCTAssertEqual($0 as? TransportError, .noMatch)
    }
  }

  func testDuplicateSearchRowsForOneIDAreOneRecording() throws {
    let saved = recording("10")
    let copies = [recording("library-A"), recording("library-A"), recording("other", seconds: 155)]
    XCTAssertEqual(try saved.matchIndex(in: copies), 0)
    XCTAssertEqual(saved.distinctMatches(in: copies), [0])
    XCTAssertThrowsError(try saved.matchIndex(in: [recording("0"), recording("0")]))
  }

  func testExplicitChoiceFollowsRecordingAcrossSearchOrderAndRejectsSubstitution() throws {
    var saved = recording("10")
    saved.selectedID = "library-B"
    let other = recording("10")
    let selected = recording("library-B")
    XCTAssertEqual(try saved.matchIndex(in: [other, selected]), 1)
    XCTAssertEqual(try saved.matchIndex(in: [selected, other]), 0)
    for wrong in [other, recording("library-B", seconds: 183), recording("library-B", title: "Other")] {
      XCTAssertThrowsError(try saved.matchIndex(in: [wrong])) {
        XCTAssertEqual($0 as? TransportError, .selectionMissing)
      }
    }
  }
}

#if canImport(MarketplaceKit)
@available(iOS 17.4, *)
final class UpdateDistributionTests: XCTestCase {
  func testOnlyTestFlightInstallsUseTheBetaFeed() {
    XCTAssertEqual(UpdateDistribution.from(.testFlight), .testFlight)
    XCTAssertEqual(UpdateDistribution.from(.appStore), .appStore)
    XCTAssertEqual(UpdateDistribution.from(.other), .unsupported)
  }
}
#endif
