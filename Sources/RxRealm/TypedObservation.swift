import Foundation
import Realm
import RealmSwift
import RxSwift

public extension ObservableType where Element: NotificationEmitter, Element.ElementType: ObjectBase {
  /// Observes selected persisted properties expressed as Swift key paths.
  static func collection(
    from collection: Element, synchronousStart: Bool = true,
    observing keyPaths: [PartialKeyPath<Element.ElementType>], on queue: DispatchQueue? = nil
  ) -> Observable<Element> {
    self.collection(from: collection, synchronousStart: synchronousStart, keyPaths: keyPaths.map(RealmSwift._name(for:)), on: queue)
  }

  /// Observes arrays with a typed Realm key-path filter.
  static func array(
    from collection: Element, synchronousStart: Bool = true,
    observing keyPaths: [PartialKeyPath<Element.ElementType>], on queue: DispatchQueue? = nil
  ) -> Observable<[Element.ElementType]> {
    array(from: collection, synchronousStart: synchronousStart, keyPaths: keyPaths.map(RealmSwift._name(for:)), on: queue)
  }

  /// Observes indexed changes with a typed Realm key-path filter.
  static func changeset(
    from collection: Element, synchronousStart: Bool = true,
    observing keyPaths: [PartialKeyPath<Element.ElementType>], on queue: DispatchQueue? = nil
  ) -> Observable<(AnyRealmCollection<Element.ElementType>, RealmChangeset?)> {
    changeset(from: collection, synchronousStart: synchronousStart, keyPaths: keyPaths.map(RealmSwift._name(for:)), on: queue)
  }

  /// Observes arrays and indexed changes with a typed Realm key-path filter.
  static func arrayWithChangeset(
    from collection: Element, synchronousStart: Bool = true,
    observing keyPaths: [PartialKeyPath<Element.ElementType>], on queue: DispatchQueue? = nil
  ) -> Observable<([Element.ElementType], RealmChangeset?)> {
    arrayWithChangeset(from: collection, synchronousStart: synchronousStart, keyPaths: keyPaths.map(RealmSwift._name(for:)), on: queue)
  }
}

public extension Observable where Element: Object {
  /// Observes an object's persisted properties using native Realm key-path filtering.
  static func from(
    object: Element, emitInitialValue: Bool = true,
    observing keyPaths: [PartialKeyPath<Element>], on queue: DispatchQueue? = nil
  ) -> Observable<Element> {
    realmObjectValues(initial: emitInitialValue ? object : nil) { handler in
      object.observe(keyPaths: keyPaths, on: queue, handler)
    }
  }
}

public extension Observable where Element: EmbeddedObject {
  /// Observes a managed embedded object. Deletion terminates the sequence with `objectDeleted`.
  static func from(
    embeddedObject: Element, emitInitialValue: Bool = true, on queue: DispatchQueue? = nil
  ) -> Observable<Element> {
    realmObjectValues(initial: emitInitialValue ? embeddedObject : nil) { handler in
      embeddedObject.observe(on: queue, handler)
    }
  }
}

public extension Observable {
  /// Observes a managed projection. Deletion terminates the sequence with `objectDeleted`.
  static func from<Root>(
    projection: Element, emitInitialValue: Bool = true,
    observing keyPaths: [PartialKeyPath<Element>]? = nil, on queue: DispatchQueue? = nil
  ) -> Observable<Element> where Element: Projection<Root> {
    realmObjectValues(initial: emitInitialValue ? projection : nil) { handler in
      if let keyPaths {
        return projection.observe(keyPaths: keyPaths, on: queue, handler)
      }
      return projection.observe(on: queue, handler)
    }
  }
}

private func realmObjectValues<Value>(
  initial: Value?, observe: @escaping (@escaping (ObjectChange<Value>) -> Void) -> NotificationToken
) -> Observable<Value> {
  Observable.create { observer in
    if let initial {
      observer.onNext(initial)
    }
    let token = observe { change in
      switch change {
      case let .change(value, _):
        observer.onNext(value)
      case .deleted:
        observer.onError(RxRealmError.objectDeleted)
      case let .error(error):
        observer.onError(error)
      }
    }
    return Disposables.create { token.invalidate() }
  }
}
