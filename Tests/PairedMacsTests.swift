import XCTest

@testable import Core

final class PairedMacsTests: XCTestCase {
  func testOriginalPairingSurvivesAddingAndSwitching() throws {
    let a = Pairing()
    let b = Pairing()
    let encoder = JSONEncoder()
    var list = try PairedMacs.load(encoder.encode(a))
    XCTAssertEqual(list.selected?.pairing, a)
    list.learnHost("Office")
    list.add(b)
    list.learnHost("Studio")
    list = try PairedMacs.load(encoder.encode(list))
    XCTAssertEqual(list.selected?.pairing, b)
    list.select(a.id)
    XCTAssertEqual(list.selected?.host, "Office")
    XCTAssertEqual(list.selected?.pairing, a)
    list.select(UUID())
    XCTAssertEqual(list.selected?.pairing, a)
  }

  func testForgetNeverTransfersControl() throws {
    let a = Pairing()
    let b = Pairing()
    var list = PairedMacs()
    list.add(a)
    list.add(b)
    list.forget(a.id)
    XCTAssertEqual(list.selected?.pairing, b)
    list.add(a)
    list.forget(a.id)
    list = try PairedMacs.load(JSONEncoder().encode(list))
    XCTAssertNil(list.selected)
    XCTAssertEqual(list.entries.map(\.pairing), [b])
    list.select(b.id)
    XCTAssertEqual(list.selected?.pairing, b)
  }

  func testDuplicateNamesAndRescans() {
    let a = Pairing()
    let b = Pairing()
    var list = PairedMacs()
    list.add(a)
    list.learnHost("Mac")
    list.add(b)
    list.learnHost("Mac")
    XCTAssertNotEqual(list.label(for: list.entries[0]), list.label(for: list.entries[1]))
    list.rename(a.id, to: " Office ")
    list.add(a)
    XCTAssertEqual(list.entries.count, 2)
    XCTAssertEqual(list.selected?.name, "Office")
    list.rename(a.id, to: "")
    XCTAssertEqual(list.selected?.name, "Mac")
  }

  func testUnreadablePairingsAreNotTreatedAsEmpty() throws {
    XCTAssertThrowsError(try PairedMacs.load(Data("{}".utf8)))
    XCTAssertTrue(try PairedMacs.load(nil).entries.isEmpty)
  }
}
