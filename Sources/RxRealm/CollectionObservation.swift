import Foundation
import RealmSwift
import RxSwift

extension MutableSet: NotificationEmitter {
  public typealias ElementType = Element

  public func toArray() -> [Element] {
    Array(self)
  }

  public func toAnyCollection() -> AnyRealmCollection<Element> {
    AnyRealmCollection(self)
  }
}

public extension Observable {
  /// Observes a managed map, including the keys inserted, deleted, or modified.
  /// Realm delivers the initial event and updates on the supplied serial queue, or on the subscribing
  /// thread's run loop by default. A Realm notification error terminates the observable.
  static func mapChanges<Collection: RealmKeyedCollection>(
    from collection: Collection, keyPaths: [String]? = nil, on queue: DispatchQueue? = nil
  ) -> Observable<Element> where Element == RealmMapChange<Collection> {
    Observable.create { observer in
      let token = collection.observe(keyPaths: keyPaths, on: queue) { change in
        switch change {
        case let .error(error):
          observer.onError(error)
        case .initial, .update:
          observer.onNext(change)
        }
      }
      return Disposables.create { token.invalidate() }
    }
  }

  /// Observes a managed sectioned result or an individual results section.
  /// The initial event and updates carry Realm's row index paths and section insertion/deletion sets.
  /// Realm delivers the events on the supplied serial queue or on the subscribing thread's run loop.
  static func sectionedChanges<Collection: RealmSectionedResult>(
    from collection: Collection, keyPaths: [String]? = nil, on queue: DispatchQueue? = nil
  ) -> Observable<Element> where Element == SectionedResultsChange<Collection> {
    Observable.create { observer in
      let token = collection.observe(keyPaths: keyPaths, on: queue, observer.onNext)
      return Disposables.create { token.invalidate() }
    }
  }
}
