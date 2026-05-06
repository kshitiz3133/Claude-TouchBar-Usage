import Foundation

public enum UsageError: Error, Equatable {
    case notSignedIn
    case decodingFailed(String)
    case http(Int)
    case network(String)
}
