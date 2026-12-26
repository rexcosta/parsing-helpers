import Foundation

public enum SourceFileError: Error, Sendable, Equatable, Codable {
  case fileNotFound(URL)
  case invalidEncoding(URL)
  case permissionDenied(URL)
  /// It is there and may be read, but reading it fails, for example because it is a folder.
  case readFailed(URL)
}
