import Combine
import RealmSwift
import RxRealm
import XCTest

final class RxRealmCombineWriteTests: XCTestCase {
  private enum WriteFailure: Error {
    case rejected
  }

  func testWritesInOrderAndPublishesCommittedValues() {
    let realm = realmInMemory(#function)
    let completed = expectation(description: "Publisher finished")
    var counts: [Int] = []
    let token = ["first", "second", "third"].publisher
      .writeToRealm(configuration: realm.configuration) { target, name in
        target.add(Dog(name))
        return target.objects(Dog.self).count
      }
      .receive(on: DispatchQueue.main)
      .sink(receiveCompletion: { completion in
        if case let .failure(error) = completion { XCTFail("Unexpected write failure: \(error)") }
        completed.fulfill()
      }, receiveValue: { count in
        counts.append(count)
      })
    defer { token.cancel() }

    wait(for: [completed], timeout: testTimeout)
    XCTAssertEqual(counts, [1, 2, 3])
    realm.refresh()
    XCTAssertEqual(Array(realm.objects(Dog.self).map(\.name)), ["first", "second", "third"])
  }

  func testFailureRollsBackAndStopsSubsequentWrites() {
    let realm = realmInMemory(#function)
    let completed = expectation(description: "Publisher failed")
    var names: [String] = []
    let token = ["committed", "rejected", "skipped"].publisher
      .handleEvents(receiveRequest: { XCTAssertEqual($0, .max(1)) })
      .writeToRealm(configuration: realm.configuration) { target, name in
        target.add(Dog(name))
        if name == "rejected" { throw WriteFailure.rejected }
        return name
      }
      .receive(on: DispatchQueue.main)
      .sink(receiveCompletion: { completion in
        guard case let .failure(error) = completion, error as? WriteFailure == .rejected else {
          XCTFail("Expected the original transaction error")
          completed.fulfill()
          return
        }
        completed.fulfill()
      }, receiveValue: { names.append($0) })
    defer { token.cancel() }

    wait(for: [completed], timeout: testTimeout)
    XCTAssertEqual(names, ["committed"])
    realm.refresh()
    XCTAssertEqual(Array(realm.objects(Dog.self).map(\.name)), ["committed"])
  }
}
