import Foundation

public struct SourceLineIndex: Sendable, Equatable, Codable {
  private let lineStarts: [Int]
  private let terminatorLengths: [Int]
  private let sourceLength: Int

  public init(_ source: String) {
    var source = source
    source.makeContiguousUTF8() // `NSString` can give UTF-16, and there the way to a byte is long
    var starts: [Int] = [0]
    var terminators: [Int] = []
    let utf8 = source.utf8
    var i = utf8.startIndex
    while i < utf8.endIndex {
      let byte = utf8[i]
      if byte == 0x0D { // CR
        let next = utf8.index(after: i)
        if next < utf8.endIndex && utf8[next] == 0x0A { // CRLF
          let afterLF = utf8.index(after: next)
          terminators.append(2)
          if afterLF < utf8.endIndex {
            starts.append(utf8.distance(from: utf8.startIndex, to: afterLF))
          }
          i = afterLF
        } else {
          terminators.append(1)
          if next < utf8.endIndex {
            starts.append(utf8.distance(from: utf8.startIndex, to: next))
          }
          i = next
        }
      } else if byte == 0x0A { // LF
        let next = utf8.index(after: i)
        terminators.append(1)
        if next < utf8.endIndex {
          starts.append(utf8.distance(from: utf8.startIndex, to: next))
        }
        i = next
      } else {
        i = utf8.index(after: i)
      }
    }
    // Last line has no terminator
    terminators.append(0)
    self.lineStarts = starts
    self.terminatorLengths = terminators
    self.sourceLength = utf8.count
  }

  public var lineCount: Int {
    lineStarts.count
  }

  public func position(at offset: Int) -> SourcePosition {
    let clampedOffset = min(offset, sourceLength)
    var low = 0
    var high = lineStarts.count - 1
    while low < high {
      let mid = (low + high + 1) / 2
      if lineStarts[mid] <= clampedOffset {
        low = mid
      } else {
        high = mid - 1
      }
    }
    let line = low
    let column = clampedOffset - lineStarts[line]
    return SourcePosition(offset: clampedOffset, line: line, column: column)
  }

  public func lineRange(for line: Int) -> Range<Int> {
    guard line >= 0 && line < lineStarts.count else {
      return 0..<0
    }
    let start = lineStarts[line]
    if line + 1 < lineStarts.count {
      let nextStart = lineStarts[line + 1]
      let termLen = terminatorLengths[line]
      return start..<(nextStart - termLen)
    } else {
      return start..<sourceLength
    }
  }
}
