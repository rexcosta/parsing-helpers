import Foundation

/// The time that this thread computes while it runs `body`. Unlike the time on the clock, it does not grow when other tests or
/// programs keep the computer busy.
public func computingTime(_ body: () -> Void) -> Duration {
  let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
  body()
  return .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
}
