import Foundation

public enum DiagnosticLevel: String, Codable, Sendable {
    case info
    case success
    case warning
    case error
}

public struct DiagnosticEvent: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let level: DiagnosticLevel
    public let stage: String
    public let message: String
    public let detail: String?
    public let durationMs: Int?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: DiagnosticLevel,
        stage: String,
        message: String,
        detail: String? = nil,
        durationMs: Int? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.stage = stage
        self.message = message
        self.detail = detail
        self.durationMs = durationMs
    }
}

public enum StepState: String, Codable, Sendable {
    case pending
    case running
    case success
    case warning
    case skipped
    case failure
}

/// One visible step in a connection check. Steps are what the user reads when something goes wrong.
public struct InspectionStep: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var state: StepState
    public var detail: String?
    public var durationMs: Int?

    public init(
        id: UUID = UUID(),
        title: String,
        state: StepState = .pending,
        detail: String? = nil,
        durationMs: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.state = state
        self.detail = detail
        self.durationMs = durationMs
    }

    public static func success(_ title: String, detail: String? = nil, durationMs: Int? = nil) -> InspectionStep {
        InspectionStep(title: title, state: .success, detail: detail, durationMs: durationMs)
    }

    public static func warning(_ title: String, detail: String? = nil, durationMs: Int? = nil) -> InspectionStep {
        InspectionStep(title: title, state: .warning, detail: detail, durationMs: durationMs)
    }

    public static func failure(_ title: String, detail: String? = nil, durationMs: Int? = nil) -> InspectionStep {
        InspectionStep(title: title, state: .failure, detail: detail, durationMs: durationMs)
    }

    public static func skipped(_ title: String, detail: String? = nil) -> InspectionStep {
        InspectionStep(title: title, state: .skipped, detail: detail)
    }
}
