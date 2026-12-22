import Combine
import Foundation
import RealmSwift

public extension Publisher where Output: Sendable {
  /// Runs one Realm transaction per upstream element on a private serial queue.
  /// The closure receives a Realm confined to that queue and runs inside the transaction.
  /// Return a value snapshot or identifier to publish after the transaction commits.
  ///
  /// An upstream, open, or transaction error terminates the publisher. A thrown transaction
  /// rolls back its own changes. Cancellation cannot undo a transaction already in progress.
  func writeToRealm<Result: Sendable>(
    configuration: Realm.Configuration = .defaultConfiguration,
    _ transaction: @escaping @Sendable (Realm, Output) throws -> Result
  ) -> AnyPublisher<Result, Error> {
    Deferred {
      let queue = DispatchQueue(label: "RxRealm.Combine.writeToRealm")
      return self.mapError { $0 as Error }
        // Request a new input only after the previous transaction's publisher completes.
        .flatMap(maxPublishers: .max(1)) { input in
          Just(input)
            .receive(on: queue)
            .tryMap { input in
              let realm = try Realm(configuration: configuration, queue: queue)
              return try realm.write {
                try transaction(realm, input)
              }
            }
        }
    }
    .eraseToAnyPublisher()
  }
}
