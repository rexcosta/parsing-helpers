import Darwin

/// Finds more stack for `==` where values are nested too deeply for the thread it runs on.
///
/// `==` calls itself once per level. The depth limit of a parser does not help: it counts the stack that the parser uses,
/// and `==` can need many times as much for a level. So a type that can contain itself asks before it goes a level deeper:
///
///     guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
///
/// In each circle of types, one has to ask. Where the parser needs more stack for a level than `==` does, none has to.
///
/// Near the end of the stack, a comparison goes on with the reserve. If that is not enough, it begins again from there on a
/// new thread, which has more stack. A new thread for each value that does not fit would be simpler. But a text can have
/// thousands of small values at just that level, and each one would start a thread.
///
/// A list of pairs that are still to compare needs no thread. But then either all types between two levels put their parts
/// on it by hand, and nothing says so when one is missing. Or `==` says `true` before it knows.
package enum DeepComparison {
  /// For the work between two questions, which is up to 43 KB in a debug build, and for starting a thread.
  private static let reserve: UInt = 128 * 1024

  /// Whether there is stack for another level.
  package static var hasRoom: Bool {
    let limit = limit
    return limit != 0 && StackLimit.currentAddress >= limit
  }

  /// Compares where `hasRoom` says no.
  package static func run(_ compare: () -> Bool) -> Bool {
    let usual = limit
    if usual == 0 { // the first comparison on this thread
      limit = StackLimit.endOfStack.map { $0 + 2 * reserve } ?? 1
      return compare()
    }
    guard usual % 2 == 0 else { // The reserve is used up too. Nobody looks at this result: see below.
      limit = .max
      return false
    }
    limit = usual - reserve + 1
    let result = compare(), isComplete = limit != .max
    limit = usual
    return isComplete ? result : onNewThread(compare)
  }

  /// The lowest address that a comparison on this thread may reach. It is odd while the reserve is in use, `.max` when that
  /// is used up, and 0 as long as nobody has compared anything on this thread.
  private static var limit: UInt {
    get { UInt(bitPattern: pthread_getspecific(key)) }
    set { pthread_setspecific(key, UnsafeRawPointer(bitPattern: newValue)) }
  }

  private static let key: pthread_key_t = {
    var key = pthread_key_t()
    let status = pthread_key_create(&key, nil)
    guard status == 0 else { fatalError("No key for a value per thread: error \(status)") }
    return key
  }()

  /// Compares on a thread of its own, and waits for it. However many do that at once, none waits for ever: such a thread
  /// belongs to no pool, and waits for nothing but a further one of its own.
  private static func onNewThread(_ compare: () -> Bool) -> Bool {
    struct Work {
      let compare: () -> Bool
      var result = false
    }
    return withoutActuallyEscaping(compare) { compare in
      var work = Work(compare: compare)
      withUnsafeMutablePointer(to: &work) { work in
        var attributes = pthread_attr_t(), thread: pthread_t?
        pthread_attr_init(&attributes)
        defer { pthread_attr_destroy(&attributes) }
        pthread_attr_setstacksize(&attributes, 16 * 1024 * 1024)
        pthread_attr_set_qos_class_np(&attributes, qos_class_self(), 0)
        let status = pthread_create(&thread, &attributes, { work in
          let work = work.assumingMemoryBound(to: Work.self)
          work.pointee.result = work.pointee.compare()
          return nil
        }, work)
        guard status == 0, let thread else { fatalError("No thread to compare deeply nested values: error \(status)") }
        pthread_join(thread, nil)
      }
      return work.result
    }
  }
}
