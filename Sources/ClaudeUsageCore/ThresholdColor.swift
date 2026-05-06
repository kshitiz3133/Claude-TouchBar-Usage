public enum SemanticColor: String, Equatable {
    case green, yellow, red
}

public enum ThresholdColor {
    public static func semantic(for percent: Double) -> SemanticColor {
        switch percent {
        case ..<60:  return .green
        case ..<85:  return .yellow
        default:     return .red
        }
    }
}
