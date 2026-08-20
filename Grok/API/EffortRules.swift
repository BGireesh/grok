import Foundation

enum EffortRules {
    static func allowed(for modelID: String) -> [Effort] {
        switch modelID {
        case "grok-4.6":
            return [.low, .medium, .high, .xhigh]
        case "grok-4.5":
            return [.low, .medium, .high]
        case "grok-4.3":
            return [.none, .low, .medium, .high]
        default:
            return []
        }
    }

    static func `default`(for modelID: String) -> Effort? {
        switch modelID {
        case "grok-4.6", "grok-4.5":
            return .high
        case "grok-4.3":
            return .low
        default:
            return nil
        }
    }

    static func encode(effort: Effort?, modelID: String) -> String? {
        guard let effort, allowed(for: modelID).contains(effort) else { return nil }
        return effort.rawValue
    }
}
