//
//  RxRealmObjectTests.swift
//  RxRealm
//
//  Created by Marin Todorov on 10/31/16.
//  Copyright © 2016 CocoaPods. All rights reserved.
//

import XCTest

import RealmSwift
import RxRealm
import RxSwift

class RxRealmObjectTests: XCTestCase {
  let allTests = [
    "testObjectChangeNotifications": testObjectChangeNotifications,
    "testObjectEmitsInitialChange": testObjectEmitsInitialChange,
    "testObjectDoesntEmitInitialValue": testObjectDoesntEmitInitialValue,
    "testObjectPropertyChangeNotifications": testObjectPropertyChangeNotifications,
    "testObjectChangeNotificationsForProperties": testObjectChangeNotificationsForProperties,
    "testObjectChangeNotificationsIgnoreUnobservedProperties": testObjectChangeNotificationsIgnoreUnobservedProperties
  ]
  func testObjectChangeNotifications() {
    let realm = realmInMemory(#function)

    // create object
    let idValue = 1024
    let obj = UniqueObject(idValue)
    try! realm.write {
      realm.add(obj)
    }

    let objectNotifications = Observable<UniqueObject>.from(object: obj)
      .map { $0.name }

    XCTAssertEqual(try objectNotifications.toBlocking(timeout: testTimeout).first()!, "")

    DispatchQueue.main.async {
      try! realm.write {
        obj.name = "test1"
      }
    }
    XCTAssertEqual(try objectNotifications.skip(1).toBlocking(timeout: testTimeout).first()!, "test1")

    let backgroundWrite = {
      let realm = realmInMemory(#function)
      try! realm.write {
        realm.objects(UniqueObject.self).filter("id == %@", idValue).first!.name = "test2"
      }
    }

    XCTAssertEqual(try objectNotifications.skip(1).onSubscribeInBackground(backgroundWrite).toBlocking(timeout: testTimeout).first()!, "test2")

    // delete the object to trigger an error
    DispatchQueue.main.async {
      try! realm.write {
        realm.delete(obj)
      }
    }

    XCTAssertThrowsError(try objectNotifications.skip(1).toBlocking(timeout: testTimeout).first()!) { error in
      XCTAssertEqual(error as! RxRealmError, RxRealmError.objectDeleted)
    }
  }

  func testObjectUpdatesUseObjectFromDeliveryQueue() throws {
    let realm = realmInMemory(#function)
    let object = UniqueObject(1024)
    object.name = "initial"
    try realm.write { realm.add(object) }

    let queue = DispatchQueue(label: #function)
    let update = expectation(description: "Object update on the observation queue")
    let subscription = Observable.from(object: object, on: queue)
      .skip(1)
      .take(1)
      .subscribe(onNext: { observedObject in
        dispatchPrecondition(condition: .onQueue(queue))
        XCTAssertEqual(observedObject.name, "updated")
        update.fulfill()
      }, onError: { error in
        XCTFail("Unexpected Realm observation error: \(error)")
      })
    defer { subscription.dispose() }

    // Realm enqueues registration on the notification queue.
    queue.sync {}
    try realm.write { object.name = "updated" }
    wait(for: [update], timeout: testTimeout)
  }

  func testObjectEmitsInitialChange() {
    let realm = realmInMemory(#function)

    let obj = UniqueObject(1024)
    try! realm.write {
      realm.add(obj)
    }

    var result = false

    // emits upon subscription
    let subscription = Observable.from(object: obj, emitInitialValue: true)
      .subscribe(onNext: { _ in
        result = true
      })

    XCTAssertEqual(result, true)
    subscription.dispose()
  }

  func testObjectDoesntEmitInitialValue() {
    let realm = realmInMemory(#function)

    let obj = UniqueObject(1024)
    try! realm.write {
      realm.add(obj)
    }

    var result = false

    // doesn't emit upon subscription
    let subscription = Observable.from(object: obj, emitInitialValue: false)
      .subscribe(onNext: { _ in
        result = true
      })

    XCTAssertEqual(result, false)
    subscription.dispose()
  }

  func testObjectPropertyChangeNotifications() {
    let realm = realmInMemory(#function)

    let obj = UniqueObject(1024)
    try! realm.write {
      realm.add(obj)
    }

    let objectNotifications = Observable.propertyChanges(object: obj)
      .map { "\($0.name):\($0.newValue!)" }

    DispatchQueue.main.async {
      try! realm.write {
        obj.name = "test1"
      }
    }
    XCTAssertEqual(try objectNotifications.toBlocking(timeout: testTimeout).first()!, "name:test1")

    let backgroundWrite = {
      let realm = realmInMemory(#function)
      try! realm.write {
        realm.objects(UniqueObject.self).first!.name = "test2"
      }
    }
    XCTAssertEqual(try objectNotifications.onSubscribeInBackground(backgroundWrite).toBlocking(timeout: testTimeout).first()!, "name:test2")

    // delete the object to trigger an error
    DispatchQueue.main.async {
      try! realm.write {
        realm.delete(obj)
      }
    }
    XCTAssertThrowsError(try objectNotifications.toBlocking(timeout: testTimeout).first()!) { error in
      XCTAssertEqual(error as! RxRealmError, RxRealmError.objectDeleted)
    }
  }

  func testObjectChangeNotificationsForProperties() {
    let realm = realmInMemory(#function)

    let obj = UniqueObject(1024)
    try! realm.write {
      realm.add(obj)
    }

    let objectNotifications = Observable.from(object: obj, emitInitialValue: false, properties: ["name"])
      .map { "\($0.name)" }

    DispatchQueue.main.async {
      try! realm.write {
        obj.name = "test1"
      }
    }
    XCTAssertEqual(try objectNotifications.toBlocking(timeout: testTimeout).first()!, "test1")

    let backgroundWrite = {
      let realm = realmInMemory(#function)
      try! realm.write {
        realm.objects(UniqueObject.self).first!.name = "test2"
      }
    }
    XCTAssertEqual(try objectNotifications.onSubscribeInBackground(backgroundWrite).toBlocking(timeout: testTimeout).first()!, "test2")

    // delete the object to trigger an error
    DispatchQueue.main.async {
      try! realm.write {
        realm.delete(obj)
      }
    }
    XCTAssertThrowsError(try objectNotifications.toBlocking(timeout: testTimeout).first()!) { error in
      XCTAssertEqual(error as! RxRealmError, RxRealmError.objectDeleted)
    }
  }

  func testObjectChangeNotificationsIgnoreUnobservedProperties() throws {
    let realm = realmInMemory(#function)

    let dog = Dog("rex")
    try realm.write {
      realm.add(dog)
    }

    let names = Observable.from(object: dog, emitInitialValue: false, properties: ["name"])
      .map { $0.name }

    DispatchQueue.main.async {
      try! realm.write { dog.age = 3 }
      try! realm.write { dog.name = "max" }
    }

    // The age change is filtered out, so the first emission is the name change.
    XCTAssertEqual(try names.toBlocking(timeout: testTimeout).first(), "max")
  }
}
