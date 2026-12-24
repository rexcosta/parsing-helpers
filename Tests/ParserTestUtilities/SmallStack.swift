import Foundation

/// Runs `body` on a thread with 512 KB of stack, as much as a `Task` thread has, and returns its result.
public func onSmallStack<T: Sendable>(_ body: @escaping @Sendable () -> T) -> T {
  nonisolated(unsafe) var result: T?
  let done = DispatchSemaphore(value: 0)
  let thread = Thread {
    result = body()
    done.signal()
  }
  thread.stackSize = 512 * 1024
  thread.start()
  done.wait()
  return result!
}
