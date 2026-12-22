import RealmSwift
import RxRealm
import XCTest

private actor SnapshotRealmOwner {
  private(set) var projectionCount = 0

  func insert(_ name: String, in configuration: Realm.Configuration) async throws {
    let realm = try await Realm.open(configuration: configuration)
    try await realm.asyncWrite { realm.add(Dog(name)) }
  }

  func recordProjection() {
    projectionCount += 1
  }
}

final class RxRealmSnapshotsTests: XCTestCase {
  private enum SnapshotFailure: Error {
    case rejected
  }

  func testActorSnapshotsYieldInitialStateAndUpdates() async {
    let configuration = Realm.Configuration(inMemoryIdentifier: #function)
    let owner = SnapshotRealmOwner()
    let received = expectation(description: "Initial and updated snapshots")
    let task = Task {
      defer { received.fulfill() }
      do {
        let snapshots = try await RealmSnapshots.collection(configuration: configuration, on: owner) { _, realm in
          realm.objects(Dog.self)
        } snapshot: { actor, dogs in
          actor.recordProjection()
          return Array(dogs.map(\.name))
        }
        var iterator = snapshots.makeAsyncIterator()
        let initial = try await iterator.next()
        XCTAssertEqual(initial, [])
        try await owner.insert("rex", in: configuration)
        let updated = try await iterator.next()
        XCTAssertEqual(updated, ["rex"])
        let projections = await owner.projectionCount
        XCTAssertEqual(projections, 2)
      } catch {
        XCTFail("Unexpected snapshot error: \(error)")
      }
    }
    defer { task.cancel() }
    await fulfillment(of: [received], timeout: testTimeout)
  }

  func testSnapshotFailureTerminatesStream() async throws {
    let configuration = Realm.Configuration(inMemoryIdentifier: #function)
    let owner = SnapshotRealmOwner()
    let snapshots = try await RealmSnapshots.collection(configuration: configuration, on: owner) { _, realm in
      realm.objects(Dog.self)
    } snapshot: { _, _ -> Int in
      throw SnapshotFailure.rejected
    }

    let completed = expectation(description: "Snapshot error terminates iteration")
    let task = Task {
      defer { completed.fulfill() }
      var iterator = snapshots.makeAsyncIterator()
      do {
        _ = try await iterator.next()
        XCTFail("Expected the snapshot failure")
      } catch SnapshotFailure.rejected {
      } catch {
        XCTFail("Unexpected snapshot error: \(error)")
      }
    }
    defer { task.cancel() }
    await fulfillment(of: [completed], timeout: testTimeout)
  }

  func testCancellationTerminatesWaitingIterator() async throws {
    let configuration = Realm.Configuration(inMemoryIdentifier: #function)
    let owner = SnapshotRealmOwner()
    let snapshots = try await RealmSnapshots.collection(configuration: configuration, on: owner) { _, realm in
      realm.objects(Dog.self)
    } snapshot: { _, dogs in
      dogs.count
    }

    let started = expectation(description: "Initial snapshot was received")
    let completed = expectation(description: "Cancelled iterator finished")
    let task = Task {
      defer { completed.fulfill() }
      do {
        var iterator = snapshots.makeAsyncIterator()
        let count = try await iterator.next()
        XCTAssertEqual(count, 0)
        started.fulfill()
        let next = try await iterator.next()
        XCTAssertNil(next)
      } catch {
        XCTFail("Unexpected iterator error: \(error)")
      }
    }
    defer { task.cancel() }
    await fulfillment(of: [started], timeout: testTimeout)
    task.cancel()
    await fulfillment(of: [completed], timeout: testTimeout)
  }
}
