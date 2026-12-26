import Foundation

/// `text` as `NSString` can give it to Swift: stored as UTF-16 and not as UTF-8.
public func storedAsUTF16(_ text: String) -> String {
  let units = Array(text.utf16)
  return NSString(characters: units, length: units.count) as String
}

/// Reads a text of 40 KB that is stored as UTF-16, and says what is wrong: it has to give the same result as the text that is
/// stored as UTF-8, and must not take much longer.
///
/// In UTF-16, the way to a byte goes through all characters before it. Who looks for each token from the beginning goes thousands
/// of times through the whole text, and needs seconds.
///
/// The text needs a character that is not ASCII, because Foundation does not store others as UTF-16.
///
/// - Parameter part: Stands between `start` and `end` as often as it fits.
public func faultsOfReadingUTF16<Result: Equatable>(
  _ start: String = "", repeating part: String, _ end: String = "", read: (String) -> Result
) -> [String] {
  let text = start + String(repeating: part, count: 40_000 / part.utf8.count) + end, other = storedAsUTF16(text)
  guard text.isContiguousUTF8, !other.isContiguousUTF8 else { return ["both texts are stored in the same way, so this checks nothing"] }
  var time = Duration.seconds(1_000), otherTime = time
  for _ in 0..<3 { // one run alone can be slow because of other programs
    var result: Result?, otherResult: Result?
    time = min(time, computingTime { result = read(text) })
    otherTime = min(otherTime, computingTime { otherResult = read(other) })
    guard result == otherResult else { return ["the results are different"] }
    if otherTime < time * 5 + .milliseconds(50) { return [] }
  }
  return ["it takes \(otherTime) and not \(time)"]
}
