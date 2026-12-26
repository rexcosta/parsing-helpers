import Darwin

/// Stops a recursive parser before it runs off the end of its thread's stack.
///
/// Create one when a parse starts, on the thread that parses, and ask `isReached` before every step that
/// goes a nesting level deeper. Never store one in a parser: it belongs to the thread it was made on.
///
/// A fixed nesting count cannot do this job. One level costs up to ten times more stack in a debug build
/// than in a release build, and a `Task` thread has about 512 KB where the main thread has 8 MB.
package struct StackLimit: Sendable {
  /// The lowest address the parse may reach. The stack grows down.
  private let lowestAddress: UInt

  /// - Parameter budget: The most stack the parse may use, in bytes. A result built within the default
  ///   can also be freed on a `Task` thread; freeing recurses too, but needs less per level.
  package init(budget: UInt = 384 * 1024) {
    // 64 KB for the work after the last check
    lowestAddress = Self.endOfStack.map { max(Self.currentAddress - budget, $0 + 64 * 1024) } ?? 0
  }

  package var isReached: Bool { Self.currentAddress < lowestAddress }

  /// Like `isReached`, with `bytes` of the budget set aside. Nesting that is read in a loop costs no stack to
  /// parse, but the resulting tree still needs some when it is freed.
  package func isReached(reserving bytes: Int) -> Bool { Self.currentAddress < lowestAddress + UInt(bytes) }

  /// The lowest address of the stack of this thread. Nil if local variables are not on it: the address sanitizer can keep
  /// them somewhere else ("Detect use of stack after return" in Xcode). Then nothing says how much stack is left, and there
  /// is no limit.
  private static var endOfStack: UInt? {
    let thread = pthread_self(), start = UInt(bitPattern: pthread_get_stackaddr_np(thread))
    let end = start - UInt(pthread_get_stacksize_np(thread))
    return (end..<start).contains(currentAddress) ? end : nil
  }

  private static var currentAddress: UInt {
    var marker: UInt8 = 0
    return withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
  }
}
