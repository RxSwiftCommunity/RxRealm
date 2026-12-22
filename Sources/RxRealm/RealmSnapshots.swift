import RealmSwift

/// Async observation that projects live Realm collections into values safe to send to other actors.
public enum RealmSnapshots {
  /// Opens and queries a Realm on `actor`, then yields an initial snapshot and subsequent snapshots.
  /// Both closures execute on that actor. Return a managed collection from the supplied Realm.
  ///
  /// The sequence retains only the latest pending snapshot. Each snapshot represents the entire
  /// result. Cancelling iteration removes the Realm notification token.
  public static func collection<Owner: Actor, Collection: RealmCollection, Snapshot: Sendable>(
    configuration: Realm.Configuration = .defaultConfiguration,
    on actor: isolated Owner,
    keyPaths: [String]? = nil,
    query: (isolated Owner, Realm) throws -> Collection,
    snapshot: @escaping @Sendable (isolated Owner, Collection) throws -> Snapshot
  ) async throws -> AsyncThrowingStream<Snapshot, Error> {
    let realm = try await Realm.open(configuration: configuration, _isolation: actor)
    try Task.checkCancellation()
    let collection = try query(actor, realm)
    let (stream, continuation) = AsyncThrowingStream<Snapshot, Error>.makeStream(
      bufferingPolicy: .bufferingNewest(1)
    )
    let token = await collection.observe(keyPaths: keyPaths, on: actor) { owner, change in
      do {
        switch change {
        case let .initial(collection), let .update(collection, _, _, _):
          continuation.yield(try snapshot(owner, collection))
        case let .error(error):
          continuation.finish(throwing: error)
        }
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in token.invalidate() }
    if Task.isCancelled {
      continuation.finish(throwing: CancellationError())
      throw CancellationError()
    }
    return stream
  }
}
