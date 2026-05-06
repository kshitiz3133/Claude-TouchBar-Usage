import Foundation

public enum UsageError: Error, Equatable {
    case notSignedIn
    case keychainStatus(Int32)
    case decodingFailed(String)
    case http(Int)
    case network(String)
}
