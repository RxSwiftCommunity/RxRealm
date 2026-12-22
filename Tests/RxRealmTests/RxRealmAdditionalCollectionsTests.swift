import RealmSwift
import RxRealm
import RxSwift
import XCTest

final class CollectionOwner: Object {
  @Persisted var set: MutableSet<Int>
  @Persisted var map: Map<String, Int>
}

final class RxRealmAdditionalCollectionsTests: XCTestCase {
  func testMutableSetArrayAndChangeset() throws {
    let realm = realmInMemory(#function)
    let owner = CollectionOwner()
    owner.set.insert(10)
    try realm.write { realm.add(owner) }

    var values: Set<Int> = []
    var changes: RealmChangeset?
    let subscription = Observable.arrayWithChangeset(from: owner.set, synchronousStart: false)
      .subscribe(onNext: { array, changeset in
        values = Set(array)
        changes = changeset
      })
    defer { subscription.dispose() }

    XCTAssertTrue(runRunLoop { values == [10] })
    XCTAssertNil(changes)
    try realm.write { owner.set.insert(20) }
    XCTAssertTrue(runRunLoop { values == [10, 20] })
    XCTAssertEqual(changes?.inserted.count, 1)
    XCTAssertEqual(changes?.deleted, [])
  }

  func testMapChangesRetainKeys() throws {
    let realm = realmInMemory(#function)
    let owner = CollectionOwner()
    owner.map["removed"] = 1
    owner.map["updated"] = 2
    try realm.write { realm.add(owner) }

    var receivedInitialValue = false
    var receivedUpdate = false
    let subscription = Observable.mapChanges(from: owner.map)
      .subscribe(onNext: { change in
        switch change {
        case let .initial(map):
          XCTAssertEqual(map["removed"], 1)
          receivedInitialValue = true
        case let .update(map, deletions, insertions, modifications):
          XCTAssertEqual(deletions, ["removed"])
          XCTAssertEqual(insertions, ["inserted"])
          XCTAssertEqual(modifications, ["updated"])
          XCTAssertEqual(map["updated"], 3)
          receivedUpdate = true
        case .error:
          XCTFail("Map notification errors are observable errors")
        }
      }, onError: { error in XCTFail("Unexpected map error: \(error)") })
    defer { subscription.dispose() }

    XCTAssertTrue(runRunLoop { receivedInitialValue })
    try realm.write {
      owner.map["removed"] = nil
      owner.map["inserted"] = 1
      owner.map["updated"] = 3
    }
    XCTAssertTrue(runRunLoop { receivedUpdate })
  }

  func testSectionedChangesRetainRowsAndSections() throws {
    let realm = realmInMemory(#function)
    try realm.write { realm.add(Dog("first")) }
    let sections = realm.objects(Dog.self).sectioned(by: \.name)
    var receivedInitialValue = false
    var receivedSectionInitial = false
    var receivedRowUpdate = false
    var receivedSectionUpdate = false
    let subscription = Observable.sectionedChanges(from: sections)
      .subscribe(onNext: { change in
        switch change {
        case let .initial(results):
          XCTAssertEqual(results.count, 1)
          receivedInitialValue = true
        case let .update(results, _, _, _, inserted, deleted):
          guard !inserted.isEmpty else { return }
          XCTAssertEqual(results.count, 2)
          XCTAssertEqual(inserted, IndexSet(integer: 1))
          XCTAssertTrue(deleted.isEmpty)
          receivedSectionUpdate = true
        }
      })
    defer { subscription.dispose() }

    XCTAssertTrue(runRunLoop { receivedInitialValue })
    let sectionSubscription = Observable.sectionedChanges(from: sections[0])
      .subscribe(onNext: { change in
        switch change {
        case .initial:
          receivedSectionInitial = true
        case let .update(_, _, _, modifications, _, _):
          guard !modifications.isEmpty else { return }
          XCTAssertEqual(modifications, [IndexPath(indexes: [0, 0])])
          receivedRowUpdate = true
        }
      })
    defer { sectionSubscription.dispose() }
    XCTAssertTrue(runRunLoop { receivedSectionInitial })
    try realm.write { realm.objects(Dog.self).first!.age = 3 }
    XCTAssertTrue(runRunLoop { receivedRowUpdate })

    try realm.write { realm.add(Dog("second")) }
    XCTAssertTrue(runRunLoop { receivedSectionUpdate })
  }
}
