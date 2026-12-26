import Foundation

public enum SourceFileError: Error, Sendable, Equatable, Codable {
  /// There is no such file, or the URL is no file URL.
  case fileNotFound(URL)
  case invalidEncoding(URL)
  case permissionDenied(URL)
  /// It is there and may be read, but reading it fails, for example because it is a folder.
  case readFailed(URL)
}
