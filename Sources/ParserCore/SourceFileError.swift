import Foundation

public enum SourceFileError: Error, Sendable, Equatable, Codable {
  case fileNotFound(URL)
  case invalidEncoding(URL)
  case permissionDenied(URL)
}
