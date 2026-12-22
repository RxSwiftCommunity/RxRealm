import RealmSwift
import RxRealm
import RxSwift
import XCTest

final class TypedEmbeddedDetail: EmbeddedObject {
  @Persisted var name: String
}

final class TypedObservationOwner: Object {
  @Persisted var name: String
  @Persisted var detail: TypedEmbeddedDetail?
}

final class TypedNameProjection: Projection<TypedObservationOwner> {
  @Projected(\TypedObservationOwner.name) var displayName
}

final class RxRealmTypedObservationTests: XCTestCase {
  func testTypedCollectionOverloads() throws {
    let realm = realmInMemory(#function)
    let dog = Dog("rex")
    try realm.write { realm.add(dog) }
    let dogs = realm.objects(Dog.self)
    let paths: [PartialKeyPath<Dog>] = [\.name]
    let bag = DisposeBag()
    var eventCount = 0
    let values = Observable.collection(from: dogs, observing: paths).map { $0.first?.name }
    let arrays = Observable.array(from: dogs, observing: paths).map { $0.first?.name }
    let changes = Observable.changeset(from: dogs, observing: paths).map { $0.0.first?.name }
    let arraysWithChanges = Observable.arrayWithChangeset(from: dogs, observing: paths).map { $0.0.first?.name }
    for stream in [values, arrays, changes, arraysWithChanges] {
      stream.subscribe(onNext: { _ in eventCount += 1 }).disposed(by: bag)
    }

    XCTAssertEqual(eventCount, 4)
    XCTAssertTrue(writeAndWaitForDelivery(realm, Dog.self) { try! realm.write { dog.age = 3 } })
    XCTAssertEqual(eventCount, 4)
    try realm.write { dog.name = "max" }
    XCTAssertTrue(runRunLoop { eventCount == 8 })
  }

  func testTypedObjectKeyPathObservesLinkedProperty() throws {
    let realm = realmInMemory(#function)
    let owner = TypedObservationOwner()
    let detail = TypedEmbeddedDetail()
    detail.name = "old"
    owner.detail = detail
    try realm.write { realm.add(owner) }

    var names: [String] = []
    let subscription = Observable.from(object: owner, observing: [\.detail?.name])
      .subscribe(onNext: { names.append($0.detail?.name ?? "") })
    defer { subscription.dispose() }

    XCTAssertEqual(names, ["old"])
    XCTAssertTrue(writeAndWaitForDelivery(realm, TypedObservationOwner.self) { try! realm.write { owner.name = "ignored" } })
    XCTAssertEqual(names, ["old"])
    try realm.write { detail.name = "new" }
    XCTAssertTrue(runRunLoop { names == ["old", "new"] })
  }

  func testEmbeddedObjectAndProjectionUpdatesAndDeletion() throws {
    let realm = realmInMemory(#function)
    let owner = TypedObservationOwner()
    let detail = TypedEmbeddedDetail()
    owner.detail = detail
    try realm.write { realm.add(owner) }
    let projection = TypedNameProjection(projecting: owner)
    let bag = DisposeBag()
    var names: [String] = []
    var deletions = 0
    let onError: (Error) -> Void = { error in
      XCTAssertEqual(error as? RxRealmError, .objectDeleted)
      deletions += 1
    }
    Observable.from(embeddedObject: detail, emitInitialValue: false)
      .subscribe(onNext: { names.append($0.name) }, onError: onError)
      .disposed(by: bag)
    Observable.from(projection: projection, emitInitialValue: false, observing: [\.displayName])
      .subscribe(onNext: { names.append($0.displayName) }, onError: onError)
      .disposed(by: bag)
    Observable.from(projection: projection)
      .take(1)
      .subscribe(onNext: { XCTAssertEqual($0.displayName, "") })
      .disposed(by: bag)

    try realm.write {
      detail.name = "detail"
      owner.name = "owner"
    }
    XCTAssertTrue(runRunLoop { Set(names) == ["detail", "owner"] })
    try realm.write { realm.delete(owner) }
    XCTAssertTrue(runRunLoop { deletions == 2 })
  }
}
